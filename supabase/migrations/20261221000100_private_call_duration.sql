alter table public.private_call_requests
  add column if not exists duration_seconds integer
  generated always as (
    case
      when answered_at is null or ended_at is null then null
      else greatest(0, floor(extract(epoch from (ended_at - answered_at)))::integer)
    end
  ) stored;
