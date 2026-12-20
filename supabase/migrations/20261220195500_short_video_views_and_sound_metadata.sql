
alter table public.short_videos
  add column if not exists views_count bigint not null default 0,
  add column if not exists sound_track_url text,
  add column if not exists sound_track_title text,
  add column if not exists sound_source_video_id uuid references public.short_videos(id) on delete set null,
  add column if not exists sound_source_user_id uuid references auth.users(id) on delete set null;

create table if not exists public.short_video_views (
  video_id uuid not null references public.short_videos(id) on delete cascade,
  viewer_id uuid not null references auth.users(id) on delete cascade,
  viewed_at timestamptz not null default now(),
  primary key (video_id, viewer_id)
);

create index if not exists short_video_views_video_viewed_idx
  on public.short_video_views(video_id, viewed_at desc);

alter table public.short_video_views enable row level security;

drop policy if exists "Short owners can view their viewer list" on public.short_video_views;
create policy "Short owners can view their viewer list"
  on public.short_video_views for select
  to authenticated
  using (
    exists (
      select 1 from public.short_videos sv
      where sv.id = short_video_views.video_id
        and sv.user_id = (select auth.uid())
    )
  );

revoke all on public.short_video_views from anon, authenticated;
grant select on public.short_video_views to authenticated;

create or replace function public.record_short_video_view(p_video_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $function$
declare
  v_user uuid := auth.uid();
  v_inserted integer := 0;
  v_count bigint := 0;
begin
  if v_user is null then
    raise exception 'LOGIN_REQUIRED';
  end if;

  if not exists (
    select 1 from public.short_videos
    where id = p_video_id and (is_public = true or user_id = v_user)
  ) then
    raise exception 'VIDEO_NOT_AVAILABLE';
  end if;

  insert into public.short_video_views(video_id, viewer_id)
  values (p_video_id, v_user)
  on conflict (video_id, viewer_id) do nothing;

  get diagnostics v_inserted = row_count;

  if v_inserted > 0 then
    update public.short_videos
      set views_count = views_count + 1
      where id = p_video_id;
  end if;

  select views_count into v_count
    from public.short_videos where id = p_video_id;

  return jsonb_build_object(
    'counted', v_inserted > 0,
    'views_count', coalesce(v_count, 0)
  );
end;
$function$;

revoke all on function public.record_short_video_view(uuid) from public, anon;
grant execute on function public.record_short_video_view(uuid) to authenticated;
