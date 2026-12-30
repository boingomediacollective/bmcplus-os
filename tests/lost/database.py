"""A throwaway BMC+ database on this computer: Postgres with just enough of Supabase to run the real SQL file."""
import glob, hashlib, json, os, pathlib, shutil, subprocess, tempfile, time

ROOT = pathlib.Path(__file__).resolve().parents[2]
SAM, ALEX, VIEWER = (f"00000000-0000-4000-8000-00000000000{n}" for n in (1, 2, 3))
STUB = f"""
create role anon; create role authenticated; create role service_role;
create schema auth; grant usage on schema auth to public;
create table auth.users (id uuid primary key);
create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{{}}')::jsonb $$;
create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt() ->> 'sub')::uuid $$;
create table public.profiles (id uuid primary key references auth.users(id), role text);
create table public.admin_log (id bigint generated always as identity, at timestamptz not null default now(), actor uuid, action text not null, kind text not null, name text not null default '');
create function public.is_admin() returns boolean language sql stable security definer set search_path to '' as $$ select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'); $$;
-- Supabase hands out everything by default, so the file has to take it back itself.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
insert into auth.users values ('{SAM}'), ('{ALEX}'), ('{VIEWER}');
insert into public.profiles values ('{SAM}', 'admin'), ('{ALEX}', 'admin'), ('{VIEWER}', 'viewer');
"""


class Refused(Exception):
    pass


def text(v):
    return "null" if v is None else "'" + str(v).replace("'", "''") + "'"


class Database:
    def __init__(self):
        self.dir = tempfile.mkdtemp(prefix="bmc-db.", dir="/tmp")
        shutil.chown(self.dir, "postgres")
        self.bin = sorted(glob.glob("/usr/lib/postgresql/*/bin"))[-1]
        self.pg("initdb", "-D", f"{self.dir}/d", "-A", "trust", "-E", "UTF8")
        self.pg("pg_ctl", "-D", f"{self.dir}/d", "-w", "-o", f"-k {self.dir} -c listen_addresses=''", "-l", f"{self.dir}/log", "start")
        self.sql(STUB)
        for name in ("lost_laptops", "laptop_health"):
            self.sql((ROOT / f"services/bmcplus-tv/{name}.sql").read_text())

    def pg(self, name, *args):
        subprocess.run(["runuser", "-u", "postgres", "--", f"{self.bin}/{name}", *args], check=True, stdout=subprocess.DEVNULL, cwd="/")

    def close(self):
        self.pg("pg_ctl", "-D", f"{self.dir}/d", "-m", "immediate", "stop")
        shutil.rmtree(self.dir)

    def sql(self, sql):
        r = subprocess.run(["psql", "-X", "-q", "-t", "-A", "-h", self.dir, "-U", "postgres", "-v", "ON_ERROR_STOP=1", "-f", "-"], input=sql, text=True, capture_output=True)
        if r.returncode:
            raise Refused(r.stderr.strip())
        return r.stdout.strip()

    def as_(self, who, sql, typed=0):
        """Runs as a person, who typed their password `typed` seconds ago, or as nobody."""
        claims = json.dumps({"sub": who, "amr": [{"method": "password", "timestamp": int(time.time() - typed)}]}) if who else ""
        return self.sql(f"begin; set local role {'authenticated' if who else 'anon'}; set local request.jwt.claims to {text(claims)}; {sql}; commit;")

    def call(self, who, name, typed=0, **args):
        out = self.as_(who, f"select public.{name}({', '.join(f'{k} => {text(v)}' for k, v in args.items())})", typed)
        return out


def print_(key):
    return hashlib.sha256(key.encode()).hexdigest()
