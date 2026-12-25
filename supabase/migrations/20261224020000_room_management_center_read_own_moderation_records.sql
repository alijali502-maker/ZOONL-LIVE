-- Allow each room host/moderator who created a restriction to review their own actions.
drop policy if exists live_room_restrictions_creator_read on public.live_room_member_restrictions;
create policy live_room_restrictions_creator_read
on public.live_room_member_restrictions
for select to authenticated
using (created_by = auth.uid());
