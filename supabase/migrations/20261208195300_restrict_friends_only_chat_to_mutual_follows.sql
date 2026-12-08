create or replace function public.can_message_user(target_user uuid)
returns boolean
language plpgsql
security definer
set search_path = 'public'
as $$
declare
  sender uuid := auth.uid();
  message_setting text;
begin
  if sender is null or target_user is null or sender = target_user then
    return false;
  end if;

  if exists (
    select 1 from public.user_blocks b
    where (b.blocker_id = sender and b.blocked_id = target_user)
       or (b.blocker_id = target_user and b.blocked_id = sender)
  ) then
    return false;
  end if;

  select allow_messages_from into message_setting
  from public.messaging_preferences
  where user_id = target_user;

  if message_setting = 'everyone' then
    return true;
  end if;

  return exists (
    select 1 from public.user_follows f
    where f.follower_id = sender and f.following_id = target_user
  ) and exists (
    select 1 from public.user_follows f
    where f.follower_id = target_user and f.following_id = sender
  );
end;
$$;
revoke all on function public.can_message_user(uuid) from public, anon;
grant execute on function public.can_message_user(uuid) to authenticated;
