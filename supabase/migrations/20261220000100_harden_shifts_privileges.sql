-- DeliveryStat - least-privilege hardening for public.shifts.
--
-- Supabase's default privileges granted ALL on new public tables to
-- `authenticated`, and the original migration only *added* the four DML
-- privileges on top. TRUNCATE is not filtered by RLS, so remove the extra
-- privileges and keep only SELECT / INSERT / UPDATE / DELETE for signed-in
-- users. `anon` keeps no access at all.

revoke truncate, references, trigger on table public.shifts from authenticated;
revoke all on table public.shifts from anon;

grant select, insert, update, delete on table public.shifts to authenticated;

-- The timestamp trigger function is only ever run as a trigger; it does not
-- need to be executable through the Data API, and pinning its search_path
-- keeps `now()` resolution independent of caller-controlled schemas.
alter function public.touch_updated_at() set search_path = pg_catalog;
revoke execute on function public.touch_updated_at() from public, anon, authenticated;
