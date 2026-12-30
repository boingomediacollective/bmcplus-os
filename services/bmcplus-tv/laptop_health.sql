-- Shows crash reports and laptop health in BMC Hub.
-- Adds two tables and two functions. It changes nothing that bmcplus.tv uses today.
-- Needs lost_laptops.sql first: a laptop proves who it is with the key it has there.

create table public.os_health (
  laptop uuid primary key references public.os_laptops(id) on delete cascade,
  at timestamptz not null default now(),
  facts jsonb not null check (jsonb_typeof(facts) = 'object')
);
create table public.os_crashes (
  laptop uuid not null references public.os_laptops(id) on delete cascade,
  id text not null check (id ~ '^[0-9a-f]{32}$'),        -- the same crash has the same id, so it is one line with a count
  kind text not null check (kind in ('program', 'service', 'memory', 'system', 'drive', 'stop')),
  program text not null default '' check (char_length(program) <= 60),
  what text not null default '' check (char_length(what) <= 200),
  trace text not null default '' check (char_length(trace) <= 2000),
  version text not null default '' check (char_length(version) <= 20),
  times integer not null default 1 check (times between 1 and 1000000),
  first_at timestamptz not null,
  last_at timestamptz not null,
  done_at timestamptz,
  done_by uuid references auth.users(id) on delete set null,
  primary key (laptop, id)
);
create index os_crashes_done_by on public.os_crashes (done_by);
alter table public.os_health enable row level security;
alter table public.os_crashes enable row level security;
revoke all on public.os_health, public.os_crashes from public, anon, authenticated;
grant select on public.os_health, public.os_crashes to authenticated;
create policy "admins read health" on public.os_health for select to authenticated using ((select public.is_admin()));
create policy "admins read crashes" on public.os_crashes for select to authenticated using ((select public.is_admin()));

-- Called by the laptop without signing in. Without the right key it says nothing and changes nothing.
create function public.os_laptop_report(laptop uuid, key text, facts jsonb default null, crashes jsonb default '[]') returns jsonb
language plpgsql security definer set search_path to '' as $$
declare
  me uuid;
  c jsonb;
begin
  -- Holding the row makes two reports of one laptop wait for each other.
  select l.id into me from public.os_laptops l
  where l.id = os_laptop_report.laptop and l.key_print = encode(sha256(convert_to(os_laptop_report.key, 'UTF8')), 'hex') for no key update;
  if me is null then return jsonb_build_object('known', false); end if;

  if octet_length(facts::text) > 4000 or octet_length(crashes::text) > 100000 or jsonb_typeof(crashes) <> 'array' or jsonb_array_length(crashes) > 20 then
    raise exception 'That report is too big.';
  end if;
  if jsonb_typeof(facts) = 'object' then
    insert into public.os_health as h (laptop, facts) values (me, os_laptop_report.facts)
    on conflict on constraint os_health_pkey do update set facts = excluded.facts, at = now();
  end if;

  for c in select * from jsonb_array_elements(crashes) loop
    insert into public.os_crashes as o (laptop, id, kind, program, what, trace, version, times, first_at, last_at)
    values (me, c ->> 'id', c ->> 'kind', left(coalesce(c ->> 'program', ''), 60), left(coalesce(c ->> 'what', ''), 200), left(coalesce(c ->> 'trace', ''), 2000),
            left(coalesce(c ->> 'version', ''), 20), least(greatest((c ->> 'times')::integer, 1), 1000000),
            least(to_timestamp((c ->> 'first')::bigint), now()), least(to_timestamp((c ->> 'last')::bigint), now()))
    on conflict on constraint os_crashes_pkey do update set
      -- A crash that was sorted and happens again comes back.
      done_at = case when excluded.times > o.times then null else o.done_at end,
      done_by = case when excluded.times > o.times then null else o.done_by end,
      times = greatest(o.times, excluded.times), last_at = greatest(o.last_at, excluded.last_at);
  end loop;
  -- The newest 100 of each laptop, for at most half a year.
  delete from public.os_crashes o where o.laptop = me and (o.last_at < now() - interval '180 days'
    or o.id not in (select n.id from public.os_crashes n where n.laptop = me order by n.last_at desc, n.id limit 100));
  return jsonb_build_object('known', true);
end $$;

create function public.os_crash_done(laptop uuid, crash text, done boolean) returns void
language plpgsql security definer set search_path to '' as $$
begin
  perform public.os_laptop_guard(false);
  update public.os_crashes o set done_at = case when done then now() end, done_by = case when done then auth.uid() end
  where o.laptop = os_crash_done.laptop and o.id = crash;
  if not found then raise exception 'That report is no longer there.'; end if;
end $$;

revoke all on function public.os_laptop_report(uuid, text, jsonb, jsonb), public.os_crash_done(uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.os_laptop_report(uuid, text, jsonb, jsonb) to anon, authenticated;
grant execute on function public.os_crash_done(uuid, text, boolean) to authenticated;

-- To take it out again:
--   drop table public.os_health, public.os_crashes;
--   drop function public.os_laptop_report(uuid, text, jsonb, jsonb), public.os_crash_done(uuid, text, boolean);
