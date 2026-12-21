-- Period-specific, server-validated Creator metrics.
-- This prevents lifetime view totals from biasing each new monthly Google revenue pool.

create table if not exists public.creator_monetization_period_metrics (
  creator_user_id uuid not null references auth.users(id) on delete cascade,
  period_start date not null,
  period_end date not null,
  valid_views_count bigint not null default 0 check (valid_views_count >= 0),
  valid_likes_count bigint not null default 0 check (valid_likes_count >= 0),
  measured_at timestamptz not null default now(),
  primary key (creator_user_id, period_start, period_end),
  check (period_end >= period_start)
);

create index if not exists creator_period_metrics_range_idx
  on public.creator_monetization_period_metrics (period_start, period_end, valid_views_count desc);

alter table public.creator_monetization_period_metrics enable row level security;

drop policy if exists creator_period_metrics_read_self on public.creator_monetization_period_metrics;
create policy creator_period_metrics_read_self
  on public.creator_monetization_period_metrics
  for select to authenticated
  using (creator_user_id = auth.uid() or public.is_zoonl_owner());

create or replace function public.refresh_creator_monetization_metrics(
  p_period_start date,
  p_period_end date
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_day date := (now() at time zone 'UTC')::date;
  v_count integer := 0;
begin
  if auth.role() <> 'service_role' then
    raise exception 'Service role required';
  end if;
  if p_period_start is null or p_period_end is null or p_period_end < p_period_start then
    raise exception 'Invalid reporting period';
  end if;
  if p_period_end - p_period_start > 366 then
    raise exception 'Reporting period cannot exceed 367 days';
  end if;

  with source_metrics as (
    select
      p.id as creator_user_id,
      (select count(*) from public.user_follows f
        where f.following_id = p.id) as followers_count,
      (select count(*) from public.user_follows f
        where f.following_id = p.id
          and (f.created_at at time zone 'UTC')::date = v_day) as daily_new_followers,
      (select count(*) from public.short_video_views vv
        join public.short_videos sv on sv.id = vv.video_id
        where sv.user_id = p.id
          and vv.viewer_id <> p.id
          and coalesce(sv.visibility, 'public') = 'public'
          and coalesce(sv.is_public, true) = true) as valid_views_count,
      (select count(*) from public.short_video_views vv
        join public.short_videos sv on sv.id = vv.video_id
        where sv.user_id = p.id
          and vv.viewer_id <> p.id
          and coalesce(sv.visibility, 'public') = 'public'
          and coalesce(sv.is_public, true) = true
          and (vv.viewed_at at time zone 'UTC')::date = v_day) as daily_valid_views,
      (select count(*) from public.short_video_likes sl
        join public.short_videos sv on sv.id = sl.video_id
        where sv.user_id = p.id
          and sl.user_id <> p.id
          and coalesce(sv.visibility, 'public') = 'public'
          and coalesce(sv.is_public, true) = true) as valid_likes_count,
      (select count(*) from public.short_video_likes sl
        join public.short_videos sv on sv.id = sl.video_id
        where sv.user_id = p.id
          and sl.user_id <> p.id
          and coalesce(sv.visibility, 'public') = 'public'
          and coalesce(sv.is_public, true) = true
          and (sl.created_at at time zone 'UTC')::date = v_day) as daily_valid_likes
    from public.profiles p
  ),
  upserted as (
    insert into public.creator_monetization_metric_snapshots (
      creator_user_id, followers_count, valid_views_count, valid_likes_count,
      daily_new_followers, daily_valid_views, daily_valid_likes, measured_at,
      source
    )
    select creator_user_id, followers_count, valid_views_count, valid_likes_count,
      daily_new_followers, daily_valid_views, daily_valid_likes, now(),
      'server_validated_unique_public'
    from source_metrics
    on conflict (creator_user_id) do update set
      followers_count = excluded.followers_count,
      valid_views_count = excluded.valid_views_count,
      valid_likes_count = excluded.valid_likes_count,
      daily_new_followers = excluded.daily_new_followers,
      daily_valid_views = excluded.daily_valid_views,
      daily_valid_likes = excluded.daily_valid_likes,
      measured_at = now(),
      source = excluded.source
    returning creator_user_id
  ),
  period_upserted as (
    insert into public.creator_monetization_period_metrics (
      creator_user_id, period_start, period_end, valid_views_count,
      valid_likes_count, measured_at
    )
    select
      p.id,
      p_period_start,
      p_period_end,
      (select count(*) from public.short_video_views vv
        join public.short_videos sv on sv.id = vv.video_id
        where sv.user_id = p.id
          and vv.viewer_id <> p.id
          and coalesce(sv.visibility, 'public') = 'public'
          and coalesce(sv.is_public, true) = true
          and vv.viewed_at >= (p_period_start::timestamp at time zone 'UTC')
          and vv.viewed_at < ((p_period_end + 1)::timestamp at time zone 'UTC')),
      (select count(*) from public.short_video_likes sl
        join public.short_videos sv on sv.id = sl.video_id
        where sv.user_id = p.id
          and sl.user_id <> p.id
          and coalesce(sv.visibility, 'public') = 'public'
          and coalesce(sv.is_public, true) = true
          and sl.created_at >= (p_period_start::timestamp at time zone 'UTC')
          and sl.created_at < ((p_period_end + 1)::timestamp at time zone 'UTC')),
      now()
    from public.profiles p
    on conflict (creator_user_id, period_start, period_end) do update set
      valid_views_count = excluded.valid_views_count,
      valid_likes_count = excluded.valid_likes_count,
      measured_at = now()
    returning creator_user_id
  )
  select count(*) into v_count from upserted;

  return jsonb_build_object(
    'status', 'refreshed',
    'creators_updated', v_count,
    'period_start', p_period_start,
    'period_end', p_period_end,
    'daily_metrics_date_utc', v_day
  );
end;
$$;

revoke all on function public.refresh_creator_monetization_metrics(date, date) from public, anon, authenticated;
grant execute on function public.refresh_creator_monetization_metrics(date, date) to service_role;

create or replace function public.allocate_creator_google_revenue_batch(p_batch_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_batch public.creator_google_revenue_batches%rowtype;
  v_total_views numeric(24,0);
  v_creator_count integer := 0;
  v_allocated numeric(16,4) := 0;
  v_remaining numeric(16,4);
  v_amount numeric(16,4);
  v_row record;
  v_index integer := 0;
begin
  select * into v_batch
  from public.creator_google_revenue_batches
  where id = p_batch_id
  for update;

  if not found then
    raise exception 'Google revenue batch not found';
  end if;

  if v_batch.status = 'allocated' then
    return jsonb_build_object(
      'status', 'already_allocated',
      'batch_id', p_batch_id,
      'creator_pool_amount', v_batch.creator_pool_amount,
      'zoonl_share_amount', v_batch.zoonl_share_amount
    );
  end if;

  if v_batch.status <> 'verified' then
    raise exception 'Only verified Google revenue batches can be allocated';
  end if;

  select coalesce(sum(pm.valid_views_count), 0), count(*)
    into v_total_views, v_creator_count
  from public.creator_monetization_period_metrics pm
  join public.creator_monetization_accounts a
    on a.creator_user_id = pm.creator_user_id
   and a.status = 'active'
  where pm.period_start = v_batch.reporting_period_start
    and pm.period_end = v_batch.reporting_period_end
    and pm.valid_views_count > 0;

  if v_total_views <= 0 or v_creator_count = 0 then
    raise exception 'No active approved creators with validated views for this revenue period';
  end if;

  v_remaining := v_batch.creator_pool_amount;

  for v_row in
    select pm.creator_user_id, pm.valid_views_count
    from public.creator_monetization_period_metrics pm
    join public.creator_monetization_accounts a
      on a.creator_user_id = pm.creator_user_id
     and a.status = 'active'
    where pm.period_start = v_batch.reporting_period_start
      and pm.period_end = v_batch.reporting_period_end
      and pm.valid_views_count > 0
    order by pm.creator_user_id
  loop
    v_index := v_index + 1;
    if v_index = v_creator_count then
      v_amount := v_remaining;
    else
      v_amount := round(
        v_batch.creator_pool_amount * v_row.valid_views_count / v_total_views,
        4
      );
      v_remaining := v_remaining - v_amount;
    end if;

    if v_amount > 0 then
      insert into public.creator_earnings_ledger (
        creator_user_id, revenue_batch_id, amount, currency,
        entry_type, status, idempotency_key, description, available_at
      ) values (
        v_row.creator_user_id, v_batch.id, v_amount, v_batch.currency,
        'creator_revenue_share', 'pending',
        'google-admob:' || v_batch.source_reference || ':creator:' || v_row.creator_user_id::text,
        'Creator pool allocation weighted by validated views for this reporting period',
        null
      )
      on conflict (idempotency_key) do nothing;
      v_allocated := v_allocated + v_amount;
    end if;
  end loop;

  if round(v_allocated, 4) <> round(v_batch.creator_pool_amount, 4) then
    raise exception 'Creator ledger allocation does not reconcile to the Creator pool';
  end if;

  update public.creator_google_revenue_batches
  set status = 'allocated'
  where id = v_batch.id;

  insert into public.creator_monetization_audit_log (action, record_id, details)
  values (
    'allocate_google_revenue_by_period_views',
    v_batch.id,
    jsonb_build_object(
      'reporting_period_start', v_batch.reporting_period_start,
      'reporting_period_end', v_batch.reporting_period_end,
      'total_valid_views', v_total_views,
      'creator_count', v_creator_count,
      'creator_pool_amount', v_batch.creator_pool_amount,
      'zoonl_share_amount', v_batch.zoonl_share_amount,
      'allocated_creator_amount', v_allocated,
      'allocation_basis', 'period-specific validated public unique views'
    )
  );

  return jsonb_build_object(
    'status', 'allocated',
    'batch_id', v_batch.id,
    'creator_count', v_creator_count,
    'total_valid_views', v_total_views,
    'creator_pool_amount', v_batch.creator_pool_amount,
    'zoonl_share_amount', v_batch.zoonl_share_amount,
    'allocated_creator_amount', v_allocated
  );
end;
$$;

revoke all on function public.allocate_creator_google_revenue_batch(uuid) from public, anon, authenticated;
grant execute on function public.allocate_creator_google_revenue_batch(uuid) to service_role;
