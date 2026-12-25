-- Permit only the database scheduler (postgres session) or service_role to refresh trusted metrics.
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
  if session_user <> 'postgres' and auth.role() is distinct from 'service_role' then
    raise exception 'Trusted server execution required';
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
      (select count(*) from public.user_follows f where f.following_id = p.id) as followers_count,
      (select count(*) from public.user_follows f where f.following_id = p.id
        and (f.created_at at time zone 'UTC')::date = v_day) as daily_new_followers,
      (select count(*) from public.short_video_views vv
        join public.short_videos sv on sv.id = vv.video_id
        where sv.user_id = p.id and vv.viewer_id <> p.id
          and coalesce(sv.visibility, 'public') = 'public'
          and coalesce(sv.is_public, true) = true) as valid_views_count,
      (select count(*) from public.short_video_views vv
        join public.short_videos sv on sv.id = vv.video_id
        where sv.user_id = p.id and vv.viewer_id <> p.id
          and coalesce(sv.visibility, 'public') = 'public'
          and coalesce(sv.is_public, true) = true
          and (vv.viewed_at at time zone 'UTC')::date = v_day) as daily_valid_views,
      (select count(*) from public.short_video_likes sl
        join public.short_videos sv on sv.id = sl.video_id
        where sv.user_id = p.id and sl.user_id <> p.id
          and coalesce(sv.visibility, 'public') = 'public'
          and coalesce(sv.is_public, true) = true) as valid_likes_count,
      (select count(*) from public.short_video_likes sl
        join public.short_videos sv on sv.id = sl.video_id
        where sv.user_id = p.id and sl.user_id <> p.id
          and coalesce(sv.visibility, 'public') = 'public'
          and coalesce(sv.is_public, true) = true
          and (sl.created_at at time zone 'UTC')::date = v_day) as daily_valid_likes
    from public.profiles p
  ),
  upserted as (
    insert into public.creator_monetization_metric_snapshots (
      creator_user_id, followers_count, valid_views_count, valid_likes_count,
      daily_new_followers, daily_valid_views, daily_valid_likes, measured_at, source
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
      creator_user_id, period_start, period_end, valid_views_count, valid_likes_count, measured_at
    )
    select
      p.id, p_period_start, p_period_end,
      (select count(*) from public.short_video_views vv
        join public.short_videos sv on sv.id = vv.video_id
        where sv.user_id = p.id and vv.viewer_id <> p.id
          and coalesce(sv.visibility, 'public') = 'public'
          and coalesce(sv.is_public, true) = true
          and vv.viewed_at >= (p_period_start::timestamp at time zone 'UTC')
          and vv.viewed_at < ((p_period_end + 1)::timestamp at time zone 'UTC')),
      (select count(*) from public.short_video_likes sl
        join public.short_videos sv on sv.id = sl.video_id
        where sv.user_id = p.id and sl.user_id <> p.id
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

do $$
declare
  v_job record;
begin
  for v_job in
    select jobid from cron.job
    where jobname in ('creator-monetization-daily-metrics', 'creator-monetization-monthly-finalize')
  loop
    perform cron.unschedule(v_job.jobid);
  end loop;
end;
$$;

select cron.schedule(
  'creator-monetization-daily-metrics',
  '10 0 * * *',
  $job$
    select public.refresh_creator_monetization_metrics(
      (date_trunc('month', now() at time zone 'UTC'))::date,
      (now() at time zone 'UTC')::date
    );
  $job$
);

select cron.schedule(
  'creator-monetization-monthly-finalize',
  '20 0 1 * *',
  $job$
    select public.refresh_creator_monetization_metrics(
      (date_trunc('month', (now() at time zone 'UTC') - interval '1 month'))::date,
      (date_trunc('month', now() at time zone 'UTC') - interval '1 day')::date
    );
  $job$
);
