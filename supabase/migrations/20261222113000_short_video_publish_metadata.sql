alter table public.short_videos
  add column if not exists country_name text,
  add column if not exists country_code text,
  add column if not exists location_latitude double precision,
  add column if not exists location_longitude double precision,
  add column if not exists hashtags text[] not null default '{}'::text[],
  add column if not exists mentioned_user_ids uuid[] not null default '{}'::uuid[];

alter table public.short_videos
  add constraint short_videos_location_latitude_range
    check (location_latitude is null or location_latitude between -90 and 90),
  add constraint short_videos_location_longitude_range
    check (location_longitude is null or location_longitude between -180 and 180);

create index if not exists short_videos_hashtags_gin_idx
  on public.short_videos using gin (hashtags);

comment on column public.short_videos.country_name is
  'Creator profile country captured at publish time.';
comment on column public.short_videos.mentioned_user_ids is
  'Public profile user IDs explicitly selected from the @mention picker.';
