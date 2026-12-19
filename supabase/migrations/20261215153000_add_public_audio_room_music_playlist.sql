-- Shared audio-room playlist state and public audio storage.
alter table public.live_rooms
  add column if not exists room_music_playlist jsonb not null default '[]'::jsonb,
  add column if not exists room_music_index integer not null default 0,
  add column if not exists room_music_playing boolean not null default false,
  add column if not exists room_music_position_ms bigint not null default 0,
  add column if not exists room_music_started_at timestamptz,
  add column if not exists room_music_updated_at timestamptz not null default now();

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('zoonl-room-music', 'zoonl-room-music', true, 52428800,
        array['audio/mpeg','audio/mp4','audio/aac','audio/wav','audio/ogg','audio/x-wav'])
on conflict (id) do update set public = true, file_size_limit = 52428800,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "ZOONL room music public read" on storage.objects;
create policy "ZOONL room music public read"
on storage.objects for select to public
using (bucket_id = 'zoonl-room-music');

drop policy if exists "ZOONL room music owner upload" on storage.objects;
create policy "ZOONL room music owner upload"
on storage.objects for insert to authenticated
with check (bucket_id = 'zoonl-room-music' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "ZOONL room music owner update" on storage.objects;
create policy "ZOONL room music owner update"
on storage.objects for update to authenticated
using (bucket_id = 'zoonl-room-music' and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'zoonl-room-music' and (storage.foldername(name))[1] = auth.uid()::text);
