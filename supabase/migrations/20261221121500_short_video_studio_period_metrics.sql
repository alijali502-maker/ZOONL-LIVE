-- Creator Studio analytics: auditable qualified view events and private owner-only reports.
create table if not exists public.short_video_view_events (
  id bigint generated always as identity primary key,
  video_id uuid not null references public.short_videos(id) on delete cascade,
  viewer_id uuid not null references auth.users(id) on delete cascade,
  viewed_at timestamptz not null default now()
);
create index if not exists short_video_view_events_video_time_idx
  on public.short_video_view_events(video_id, viewed_at desc);
create index if not exists short_video_view_events_owner_time_idx
  on public.short_video_view_events(viewer_id, viewed_at desc);
alter table public.short_video_view_events enable row level security;
revoke all on public.short_video_view_events from anon, authenticated;

create or replace function public.record_short_video_view(p_video_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user uuid := auth.uid();
  v_count bigint := 0;
  v_counted boolean := false;
begin
  if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists (
    select 1 from public.short_videos
    where id = p_video_id and (is_public = true or user_id = v_user)
  ) then raise exception 'VIDEO_NOT_AVAILABLE'; end if;

  -- Keep a private lifetime-unique viewer record for creator viewer previews.
  insert into public.short_video_views(video_id, viewer_id)
  values (p_video_id, v_user)
  on conflict (video_id, viewer_id) do nothing;

  -- Count at most one qualified view per viewer/video in a 30-minute window.
  if not exists (
    select 1 from public.short_video_view_events e
    where e.video_id = p_video_id and e.viewer_id = v_user
      and e.viewed_at > now() - interval '30 minutes'
  ) then
    insert into public.short_video_view_events(video_id, viewer_id, viewed_at)
    values (p_video_id, v_user, now());
    update public.short_videos
      set views_count = views_count + 1
      where id = p_video_id;
    v_counted := true;
  end if;

  select views_count into v_count from public.short_videos where id = p_video_id;
  return jsonb_build_object('counted', v_counted, 'views_count', coalesce(v_count, 0));
end;
$function$;
revoke all on function public.record_short_video_view(uuid) from public, anon;
grant execute on function public.record_short_video_view(uuid) to authenticated;

create or replace function public.get_my_short_video_studio_analytics(p_days integer default 7)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user uuid := auth.uid();
  v_days integer := greatest(7, least(coalesce(p_days, 7), 90));
  v_from date;
  v_total_views bigint := 0;
  v_total_likes bigint := 0;
  v_total_comments bigint := 0;
  v_total_shares bigint := 0;
  v_post_count bigint := 0;
  v_followers bigint := 0;
  v_followers_gained bigint := 0;
  v_period_views bigint := 0;
  v_period_likes bigint := 0;
  v_period_comments bigint := 0;
  v_period_shares bigint := 0;
  v_daily jsonb := '[]'::jsonb;
  v_posts jsonb := '[]'::jsonb;
begin
  if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
  v_from := (now() at time zone 'UTC')::date - (v_days - 1);

  select count(*), coalesce(sum(views_count),0), coalesce(sum(likes_count),0),
         coalesce(sum(comments_count),0), coalesce(sum(shares_count),0)
    into v_post_count, v_total_views, v_total_likes, v_total_comments, v_total_shares
  from public.short_videos where user_id = v_user;

  select count(*) into v_followers
  from public.user_follows where following_id = v_user;
  select count(*) into v_followers_gained
  from public.user_follows
  where following_id = v_user and created_at >= (v_from::timestamp at time zone 'UTC');

  select count(*) into v_period_views
  from public.short_video_view_events e
  join public.short_videos sv on sv.id=e.video_id
  where sv.user_id=v_user and e.viewed_at >= (v_from::timestamp at time zone 'UTC');

  select count(*) into v_period_likes
  from public.short_video_likes l
  join public.short_videos sv on sv.id=l.video_id
  where sv.user_id=v_user and l.created_at >= (v_from::timestamp at time zone 'UTC');

  select count(*) into v_period_comments
  from public.short_video_comments c
  join public.short_videos sv on sv.id=c.video_id
  where sv.user_id=v_user and c.created_at >= (v_from::timestamp at time zone 'UTC');

  select count(*) into v_period_shares
  from public.short_video_shares sh
  join public.short_videos sv on sv.id=sh.video_id
  where sv.user_id=v_user and sh.first_shared_at >= (v_from::timestamp at time zone 'UTC');

  select coalesce(jsonb_agg(jsonb_build_object(
      'day', d.day_utc,
      'views', coalesce(c.views,0),
      'new_followers', coalesce(f.new_followers,0)
    ) order by d.day_utc), '[]'::jsonb)
    into v_daily
  from generate_series(v_from, (now() at time zone 'UTC')::date, interval '1 day') as d(day_utc)
  left join (
    select (e.viewed_at at time zone 'UTC')::date as day_utc, count(*)::bigint as views
    from public.short_video_view_events e
    join public.short_videos sv on sv.id=e.video_id
    where sv.user_id=v_user and e.viewed_at >= (v_from::timestamp at time zone 'UTC')
    group by (e.viewed_at at time zone 'UTC')::date
  ) c on c.day_utc=d.day_utc
  left join (
    select (uf.created_at at time zone 'UTC')::date as day_utc, count(*)::bigint as new_followers
    from public.user_follows uf
    where uf.following_id=v_user and uf.created_at >= (v_from::timestamp at time zone 'UTC')
    group by (uf.created_at at time zone 'UTC')::date
  ) f on f.day_utc=d.day_utc;

  select coalesce(jsonb_agg(to_jsonb(p) order by p.views_count desc, p.created_at desc), '[]'::jsonb)
    into v_posts
  from (
    select id, caption, video_url, media_type, created_at, visibility,
           views_count, likes_count, comments_count, shares_count
    from public.short_videos
    where user_id=v_user
    order by views_count desc, created_at desc
    limit 10
  ) p;

  return jsonb_build_object(
    'days',v_days,'from_date',v_from,'to_date',(now() at time zone 'UTC')::date,
    'post_count',v_post_count,'views',v_total_views,'likes',v_total_likes,
    'comments',v_total_comments,'shares',v_total_shares,'followers',v_followers,
    'followers_gained',v_followers_gained,
    'period_views',v_period_views,'period_likes',v_period_likes,
    'period_comments',v_period_comments,'period_shares',v_period_shares,
    'daily_views',v_daily,'top_posts',v_posts,
    'monetization_status','not_enabled',
    'monetization_note','Views and engagement are analytics only. Creator rewards require a separately approved and funded ZOONL monetization program.'
  );
end;
$function$;
revoke all on function public.get_my_short_video_studio_analytics(integer) from public, anon;
grant execute on function public.get_my_short_video_studio_analytics(integer) to authenticated;
