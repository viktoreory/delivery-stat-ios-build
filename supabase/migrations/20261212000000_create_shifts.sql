-- DeliveryStat 1.0 – shifts table, RLS and soft delete.
-- Apply with the Supabase CLI (`supabase db push`) or the SQL Editor.

create table public.shifts (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  started_at timestamptz not null,
  ended_at timestamptz,
  start_lat double precision,
  start_lon double precision,
  distance_meters double precision not null default 0,
  payout integer,
  events jsonb not null default '[]'::jsonb,
  route jsonb,
  route_points integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index shifts_user_started_idx
  on public.shifts (user_id, started_at desc);

create index shifts_user_updated_idx
  on public.shifts (user_id, updated_at);

-- Server-side last-write-wins timestamp.
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger shifts_touch_updated_at
before insert or update on public.shifts
for each row execute function public.touch_updated_at();

-- Row level security: users only see and modify their own rows.
alter table public.shifts enable row level security;

create policy "shifts_select_own"
on public.shifts for select
to authenticated
using ((select auth.uid()) = user_id);

create policy "shifts_insert_own"
on public.shifts for insert
to authenticated
with check ((select auth.uid()) = user_id);

create policy "shifts_update_own"
on public.shifts for update
to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

create policy "shifts_delete_own"
on public.shifts for delete
to authenticated
using ((select auth.uid()) = user_id);

-- Explicit grants for the 2026 Data API behaviour. The `anon` role must not
-- be able to read shifts.
revoke all on public.shifts from anon;
grant select, insert, update, delete on public.shifts to authenticated;
