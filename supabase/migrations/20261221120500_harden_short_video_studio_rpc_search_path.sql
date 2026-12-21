-- Pin Studio analytics RPCs to an empty search_path; all objects are schema-qualified.
alter function public.get_my_short_video_studio_analytics(integer) set search_path = '';
alter function public.record_short_video_view(uuid) set search_path = '';
revoke all on function public.get_my_short_video_studio_analytics(integer) from public, anon;
grant execute on function public.get_my_short_video_studio_analytics(integer) to authenticated;
revoke all on function public.record_short_video_view(uuid) from public, anon;
grant execute on function public.record_short_video_view(uuid) to authenticated;
