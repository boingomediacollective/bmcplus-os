-- Lets a founder lock or erase a lost bmcOS laptop from BMC Hub.
-- Adds one table and ten functions. It changes nothing that bmcplus.tv uses today.
-- A laptop proves who it is with its own key; only the key's fingerprint is kept here.

create table public.os_laptops (
  id uuid primary key,
  owner uuid references auth.users(id) on delete set null,
  name text not null check (char_length(name) between 1 and 40),
  model text not null default '' check (char_length(model) <= 80),
  kind text not null check (kind in ('laptop', 'usb')),
  version text not null default '' check (char_length(version) <= 20),
  key_print text not null check (key_print ~ '^[0-9a-f]{64}$'),
  joined_at timestamptz not null default now(),
  last_seen timestamptz,
  state text not null default 'fine' check (state in ('fine', 'lock', 'erase')),
  message text not null default '' check (char_length(message) <= 200),
  order_no bigint not null default extract(epoch from now())::bigint,   -- goes up with every order, also for a laptop that left the list and came back
  ordered_by uuid references auth.users(id) on delete set null,
  ordered_at timestamptz,
  did text not null default '' check (did in ('', 'locked', 'erasing', 'erased', 'failed')),
  did_at timestamptz,
  ticket_print text,
  ticket_for uuid,
  ticket_until timestamptz
);
alter table public.os_laptops enable row level security;
revoke all on public.os_laptops from public, anon, authenticated;
-- Everything but the fingerprints. Nobody writes to the table directly.
grant select (id, owner, name, model, kind, version, joined_at, last_seen, state, message, order_no, ordered_by, ordered_at, did, did_at)
  on public.os_laptops to authenticated;
create policy "admins read laptops" on public.os_laptops for select to authenticated using ((select public.is_admin()));

-- Whether this person typed their password in the last 10 minutes. The time comes from the sign-in itself and stays
-- the same when the sign-in is renewed, so an open laptop is not enough.
create function public.os_password_just_typed() returns boolean
language sql stable set search_path to '' as $$
  select exists (select 1 from jsonb_array_elements(case when jsonb_typeof(auth.jwt() -> 'amr') = 'array' then auth.jwt() -> 'amr' else '[]'::jsonb end) m
                 where m ->> 'method' = 'password' and to_timestamp((m ->> 'timestamp')::bigint) > now() - interval '10 minutes');
$$;

create function public.os_laptop_guard(needs_password boolean) returns void
language plpgsql set search_path to '' as $$
begin
  if not public.is_admin() then raise exception 'Only a founder can do that.'; end if;
  if needs_password and not public.os_password_just_typed() then raise exception 'Type your BMC+ password again.'; end if;
end $$;

-- ---- The laptop's side ----

create function public.os_laptop_join(laptop uuid, new_print text, new_name text, new_model text, new_kind text, new_version text) returns void
language plpgsql security definer set search_path to '' as $$
begin
  perform public.os_laptop_guard(false);
  insert into public.os_laptops as l (id, owner, name, model, kind, version, key_print)
  values (laptop, auth.uid(), left(btrim(new_name), 40), left(btrim(new_model), 80), new_kind, left(new_version, 20), new_print)
  on conflict (id) do update set owner = excluded.owner, model = excluded.model, version = excluded.version
    where l.key_print = excluded.key_print;
  if not found then raise exception 'That laptop is already known with another key.'; end if;
end $$;

-- The only thing anyone can call without signing in. Without the right key it says nothing and changes nothing.
create function public.os_laptop_check(laptop uuid, key text, now_version text default '', done_no bigint default null, done text default null) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare
  l public.os_laptops;
begin
  update public.os_laptops set
    last_seen = now(),
    version = case when now_version ~ '^[0-9A-Za-z.-]{1,20}$' then now_version else version end,
    did = case when done_no = order_no and ((state = 'lock' and done in ('locked', 'failed')) or (state = 'erase' and did <> 'erased' and done in ('erasing', 'erased', 'failed'))) then done else did end,
    did_at = case when done_no = order_no and did <> done and state <> 'fine' then now() else did_at end
  where id = laptop and key_print = encode(sha256(convert_to(key, 'UTF8')), 'hex')
  returning * into l;
  if l.id is null then return jsonb_build_object('known', false); end if;
  return jsonb_build_object('known', true, 'laptop', l.id, 'state', l.state, 'no', l.order_no, 'message', l.message);
end $$;

-- ---- The founders' side ----

create function public.os_laptop_rename(laptop uuid, new_name text) returns void
language plpgsql security definer set search_path to '' as $$
begin
  perform public.os_laptop_guard(false);
  if btrim(new_name) = '' then raise exception 'Type a name first.'; end if;
  update public.os_laptops set name = left(btrim(new_name), 40), ticket_print = null where id = laptop;
  if not found then raise exception 'That laptop is no longer on the list.'; end if;
end $$;

create function public.os_laptop_lock(laptop uuid, new_message text) returns void
language plpgsql security definer set search_path to '' as $$
declare who text;
begin
  perform public.os_laptop_guard(false);
  update public.os_laptops set state = 'lock', message = left(btrim(new_message), 200), order_no = order_no + 1,
    ordered_by = auth.uid(), ordered_at = now(), did = '', did_at = null, ticket_print = null
  where id = laptop and state <> 'erase' returning name into who;
  if who is null then raise exception 'That laptop is being erased, or is no longer on the list.'; end if;
  insert into public.admin_log (actor, action, kind, name) values (auth.uid(), 'update', 'laptops', who || ' locked');
end $$;

-- Opens a locked laptop again, or calls off an erase that the laptop hasn't picked up.
create function public.os_laptop_release(laptop uuid) returns void
language plpgsql security definer set search_path to '' as $$
declare who text;
begin
  perform public.os_laptop_guard(true);
  update public.os_laptops set state = 'fine', message = '', order_no = order_no + 1, ordered_by = auth.uid(), ordered_at = now(),
    did = '', did_at = null, ticket_print = null
  where id = laptop and (state <> 'erase' or did in ('', 'failed')) returning name into who;
  if who is null then
    if exists (select 1 from public.os_laptops where id = laptop) then raise exception 'It has already started erasing.'; end if;
    raise exception 'That laptop is no longer on the list.';
  end if;
  insert into public.admin_log (actor, action, kind, name) values (auth.uid(), 'update', 'laptops', who || ' unlocked');
end $$;

-- First yes: the password. Gives a ticket for the second.
create function public.os_laptop_erase_ask(laptop uuid) returns text
language plpgsql security definer set search_path to '' as $$
declare ticket text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  perform public.os_laptop_guard(true);
  update public.os_laptops set ticket_print = encode(sha256(convert_to(ticket, 'UTF8')), 'hex'), ticket_for = auth.uid(), ticket_until = now() + interval '10 minutes'
  where id = laptop and state <> 'erase';
  if not found then raise exception 'That laptop is being erased, or is no longer on the list.'; end if;
  return ticket;
end $$;

-- Second yes: the ticket and the laptop's name, typed out.
create function public.os_laptop_erase(laptop uuid, ticket text, typed_name text) returns void
language plpgsql security definer set search_path to '' as $$
declare l public.os_laptops;
begin
  perform public.os_laptop_guard(true);
  select * into l from public.os_laptops where id = laptop for update;
  if l.id is null or l.state = 'erase' then raise exception 'That laptop is being erased, or is no longer on the list.'; end if;
  if l.ticket_print is null or l.ticket_for is distinct from auth.uid() or l.ticket_until < now()
     or ticket is null or l.ticket_print <> encode(sha256(convert_to(ticket, 'UTF8')), 'hex') then
    raise exception 'That took a while. Start again.';
  end if;
  -- Keyboards type a straight apostrophe; names often have a curly one.
  if translate(lower(btrim(coalesce(typed_name, ''))), '’‘', '''''') <> translate(lower(btrim(l.name)), '’‘', '''''') then raise exception 'That isn’t the laptop’s name.'; end if;
  update public.os_laptops set state = 'erase', order_no = order_no + 1, ordered_by = auth.uid(), ordered_at = now(), did = '', did_at = null, ticket_print = null
  where id = laptop;
  insert into public.admin_log (actor, action, kind, name) values (auth.uid(), 'delete', 'laptops', l.name || ' set to erase');
end $$;

-- Takes a laptop off the list. Not while it is locked or waiting to erase, because then it could never be reached again.
create function public.os_laptop_forget(laptop uuid) returns void
language plpgsql security definer set search_path to '' as $$
begin
  perform public.os_laptop_guard(true);
  delete from public.os_laptops where id = laptop and (state = 'fine' or did = 'erased');
  if not found then raise exception 'Unlock it first.'; end if;
end $$;

revoke all on function public.os_password_just_typed(), public.os_laptop_guard(boolean),
  public.os_laptop_join(uuid, text, text, text, text, text), public.os_laptop_check(uuid, text, text, bigint, text),
  public.os_laptop_rename(uuid, text), public.os_laptop_lock(uuid, text), public.os_laptop_release(uuid),
  public.os_laptop_erase_ask(uuid), public.os_laptop_erase(uuid, text, text), public.os_laptop_forget(uuid) from public, anon, authenticated;
grant execute on function public.os_laptop_join(uuid, text, text, text, text, text), public.os_laptop_rename(uuid, text),
  public.os_laptop_lock(uuid, text), public.os_laptop_release(uuid), public.os_laptop_erase_ask(uuid),
  public.os_laptop_erase(uuid, text, text), public.os_laptop_forget(uuid) to authenticated;
grant execute on function public.os_laptop_check(uuid, text, text, bigint, text) to anon, authenticated;

-- To take it out again:
--   drop table public.os_laptops;
--   drop function public.os_laptop_join(uuid, text, text, text, text, text), public.os_laptop_check(uuid, text, text, bigint, text),
--     public.os_laptop_rename(uuid, text), public.os_laptop_lock(uuid, text), public.os_laptop_release(uuid), public.os_laptop_erase_ask(uuid),
--     public.os_laptop_erase(uuid, text, text), public.os_laptop_forget(uuid), public.os_laptop_guard(boolean), public.os_password_just_typed();
