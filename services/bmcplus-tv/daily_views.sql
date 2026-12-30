-- The daily views counter behind the chart in BMC Hub. This is a record of what runs in the
-- live bmcplus.tv database (Malakai approved it on 2026-12-29); building bmcOS does not run it.
--
-- A view is one person playing one episode on one day, New York time like the site's dashboard.
-- It keeps totals only, never who watched. It only adds; nothing that was there is changed.
create table public.daily_views (
  day date not null,
  episode_id text not null,
  views integer not null default 0,
  primary key (day, episode_id)
);
alter table public.daily_views enable row level security;
revoke all on public.daily_views from anon, authenticated;
grant select on public.daily_views to authenticated;
create policy "admins read daily views" on public.daily_views
  for select to authenticated using ((select public.is_admin()));

create or replace function public.count_daily_view() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  -- Players save their place every 15 seconds; only the first save of a day is a view.
  -- Both times come from the same player, so a wrong clock there can't count twice.
  if tg_op = 'UPDATE' and (new.updated_at at time zone 'America/New_York')::date
                       <= (old.updated_at at time zone 'America/New_York')::date then
    return null;
  end if;
  insert into public.daily_views as d (day, episode_id, views)
  values ((now() at time zone 'America/New_York')::date, new.episode_id, 1)
  on conflict (day, episode_id) do update set views = d.views + 1;
  return null;
exception when others then
  return null; -- counting must never get in the way of playing a video
end $$;
revoke all on function public.count_daily_view() from public, anon, authenticated;

create trigger count_daily_view after insert or update on public.watch_progress
  for each row execute function public.count_daily_view();

-- To take it out again:
--   drop trigger count_daily_view on public.watch_progress;
--   drop function public.count_daily_view();
--   drop table public.daily_views;
