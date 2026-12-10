create or replace function public.can_message_user(target_user uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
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
  ) then return false; end if;

  select mp.allow_messages_from into message_setting
  from public.messaging_preferences mp
  where mp.user_id = target_user;

  if coalesce(message_setting, 'friends_only') = 'everyone' then
    return true;
  end if;
  if message_setting = 'nobody' then return false; end if;

  return exists (
    select 1 from public.friendships f
    where f.user_one = least(sender, target_user)
      and f.user_two = greatest(sender, target_user)
  );
end;
$$;

drop policy if exists "Users can update their private message receipts" on public.private_messages;
create policy "Users can update their private message receipts"
on public.private_messages for update to authenticated
using (receiver_id = (select auth.uid()))
with check (receiver_id = (select auth.uid()));

revoke update on public.private_messages from authenticated;
grant update (is_read, read_at, delivered_at) on public.private_messages to authenticated;

create or replace function public.notify_friendship_created()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_one_name text;
  v_two_name text;
begin
  select coalesce(nullif(up.display_name,''), nullif(p.display_name,''), p.username, 'A user')
    into v_one_name
  from public.profiles p
  left join public.user_public_profiles up on up.user_id = p.id
  where p.id = new.user_one;

  select coalesce(nullif(up.display_name,''), nullif(p.display_name,''), p.username, 'A user')
    into v_two_name
  from public.profiles p
  left join public.user_public_profiles up on up.user_id = p.id
  where p.id = new.user_two;

  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values
    (new.user_one, 'Friend added', 'You are now friends with ' || coalesce(v_two_name,'a user') || '.', 'friend', new.id, false),
    (new.user_two, 'Friend added', 'You are now friends with ' || coalesce(v_one_name,'a user') || '.', 'friend', new.id, false);
  return new;
end;
$$;

drop trigger if exists trg_notify_friendship_created on public.friendships;
create trigger trg_notify_friendship_created
after insert on public.friendships
for each row execute function public.notify_friendship_created();
