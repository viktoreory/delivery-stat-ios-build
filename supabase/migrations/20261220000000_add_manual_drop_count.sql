-- DeliveryStat - manually entered drop-off count for missed shifts.
-- Apply with the Supabase CLI (`supabase db push`) or the SQL Editor before
-- uploading shifts from a client that includes this column.

alter table public.shifts
  add column if not exists manual_drop_count integer;

alter table public.shifts
  drop constraint if exists shifts_manual_drop_count_non_negative;

alter table public.shifts
  add constraint shifts_manual_drop_count_non_negative
  check (manual_drop_count is null or manual_drop_count >= 0);
