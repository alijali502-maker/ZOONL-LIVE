-- Allow each signed-in user to read only their own bookmark rows so the
-- Short Video feed and profile can hydrate the private Saved collection.
drop policy if exists short_video_saves_read_own on public.short_video_saves;
create policy short_video_saves_read_own
  on public.short_video_saves for select
  to authenticated
  using (user_id = (select auth.uid()));

grant select on public.short_video_saves to authenticated;
