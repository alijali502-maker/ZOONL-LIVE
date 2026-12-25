-- Public Short engagement totals and private per-user bookmarks.
-- Bookmark/share identities are never exposed to other users; only aggregate
-- counters live on short_videos.
alter table public.short_videos
  add column if not exists saves_count bigint not null default 0,
  add column if not exists shares_count bigint not null default 0,
  add column if not exists comments_count bigint not null default 0;

create table if not exists public.short_video_saves (
  video_id uuid not null references public.short_videos(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (video_id, user_id)
);

create table if not exists public.short_video_shares (
  video_id uuid not null references public.short_videos(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  first_shared_at timestamptz not null default now(),
  primary key (video_id, user_id)
);

alter table public.short_video_saves enable row level security;
alter table public.short_video_shares enable row level security;

revoke all on public.short_video_saves from anon, authenticated;
revoke all on public.short_video_shares from anon, authenticated;

-- Backfill counters so existing videos immediately show accurate totals.
update public.short_videos v
set saves_count = (select count(*) from public.short_video_saves s where s.video_id = v.id),
    shares_count = (select count(*) from public.short_video_shares s where s.video_id = v.id),
    comments_count = (select count(*) from public.short_video_comments c where c.video_id = v.id);

create or replace function public.toggle_short_video_save(p_video_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $function$
declare
  v_user uuid := auth.uid();
  v_saved boolean := false;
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

  delete from public.short_video_saves
  where video_id = p_video_id and user_id = v_user;

  if found then
    v_saved := false;
  else
    insert into public.short_video_saves(video_id, user_id)
    values (p_video_id, v_user)
    on conflict (video_id, user_id) do nothing;
    v_saved := true;
  end if;

  update public.short_videos v
  set saves_count = (select count(*) from public.short_video_saves s where s.video_id = p_video_id)
  where v.id = p_video_id
  returning saves_count into v_count;

  return jsonb_build_object('saved', v_saved, 'saves_count', coalesce(v_count, 0));
end;
$function$;

create or replace function public.record_short_video_share(p_video_id uuid)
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
    where id = p_video_id and is_public = true
  ) then
    raise exception 'VIDEO_NOT_AVAILABLE';
  end if;

  insert into public.short_video_shares(video_id, user_id)
  values (p_video_id, v_user)
  on conflict (video_id, user_id) do nothing;

  get diagnostics v_inserted = row_count;

  if v_inserted > 0 then
    update public.short_videos
    set shares_count = shares_count + 1
    where id = p_video_id;
  end if;

  select shares_count into v_count
  from public.short_videos where id = p_video_id;

  return jsonb_build_object('counted', v_inserted > 0, 'shares_count', coalesce(v_count, 0));
end;
$function$;

create or replace function public.sync_short_video_comment_count()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
begin
  if tg_op = 'INSERT' then
    update public.short_videos
    set comments_count = comments_count + 1
    where id = new.video_id;
    return new;
  elsif tg_op = 'DELETE' then
    update public.short_videos
    set comments_count = greatest(0, comments_count - 1)
    where id = old.video_id;
    return old;
  end if;
  return null;
end;
$function$;

drop trigger if exists trg_sync_short_video_comment_count on public.short_video_comments;
create trigger trg_sync_short_video_comment_count
after insert or delete on public.short_video_comments
for each row execute function public.sync_short_video_comment_count();

revoke all on function public.toggle_short_video_save(uuid) from public, anon;
revoke all on function public.record_short_video_share(uuid) from public, anon;
grant execute on function public.toggle_short_video_save(uuid) to authenticated;
grant execute on function public.record_short_video_share(uuid) to authenticated;

grant select (saves_count, shares_count, comments_count) on public.short_videos to authenticated;
