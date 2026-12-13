alter table public.short_videos
  add column if not exists media_type text not null default 'video';

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.short_videos'::regclass
      and conname = 'short_videos_media_type_check'
  ) then
    alter table public.short_videos
      add constraint short_videos_media_type_check
      check (media_type in ('video', 'photo'));
  end if;
end
$$;

create table if not exists public.short_video_comments (
  id uuid primary key default gen_random_uuid(),
  video_id uuid not null references public.short_videos(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  comment text not null check (char_length(btrim(comment)) between 1 and 300),
  created_at timestamptz not null default now()
);

create index if not exists short_video_comments_video_created_idx
  on public.short_video_comments (video_id, created_at desc);

alter table public.short_video_comments enable row level security;

drop policy if exists short_video_comments_read_public on public.short_video_comments;
create policy short_video_comments_read_public
  on public.short_video_comments for select
  to authenticated
  using (
    exists (
      select 1 from public.short_videos v
      where v.id = video_id and (v.is_public = true or v.user_id = (select auth.uid()))
    )
  );

drop policy if exists short_video_comments_insert_own on public.short_video_comments;
create policy short_video_comments_insert_own
  on public.short_video_comments for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.short_videos v
      where v.id = video_id and v.is_public = true
    )
  );

drop policy if exists short_video_comments_delete_own on public.short_video_comments;
create policy short_video_comments_delete_own
  on public.short_video_comments for delete
  to authenticated
  using (user_id = (select auth.uid()));

grant select, insert, delete on public.short_video_comments to authenticated;
