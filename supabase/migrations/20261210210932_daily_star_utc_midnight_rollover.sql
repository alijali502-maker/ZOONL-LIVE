
select cron.schedule(
  'zoonl-daily-star-utc-rollover',
  '0 0 * * *',
  $job$
    insert into public.broadcaster_daily_stars
      (broadcaster_id, day_utc, total_coins, current_star, updated_at)
    select distinct
      r.owner_id,
      (now() at time zone 'UTC')::date,
      0,
      0,
      now()
    from public.live_rooms r
    where r.is_live = true
      and r.owner_id is not null
    on conflict (broadcaster_id, day_utc) do nothing;
  $job$
);
