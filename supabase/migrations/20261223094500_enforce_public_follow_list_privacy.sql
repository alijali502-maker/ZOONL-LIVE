drop policy if exists "Public can read follow edges" on public.user_follows;
create policy "Read only public follow edges"
on public.user_follows
for select to authenticated
using (
  follower_id = auth.uid()
  or following_id = auth.uid()
  or (
    exists (select 1 from public.user_public_profiles a where a.user_id = user_follows.follower_id and coalesce(a.follow_lists_private,false) = false)
    and exists (select 1 from public.user_public_profiles b where b.user_id = user_follows.following_id and coalesce(b.follow_lists_private,false) = false)
  )
);