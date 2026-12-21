-- Profile-level total likes received across the signed-in user's Shorts.
create or replace function public.get_my_short_video_likes_count()
returns bigint
language sql
stable
security definer
set search_path = pg_catalog, public, auth
as $function$
  select coalesce(sum(v.likes_count), 0)::bigint
  from public.short_videos v
  where v.user_id = auth.uid();
$function$;

revoke all on function public.get_my_short_video_likes_count() from public, anon;
grant execute on function public.get_my_short_video_likes_count() to authenticated;
