create or replace function public.sync_friendship_from_follow()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if exists (
      select 1 from public.user_follows reverse_follow
      where reverse_follow.follower_id = new.following_id
        and reverse_follow.following_id = new.follower_id
    ) and not exists (
      select 1 from public.user_blocks b
      where (b.blocker_id = new.follower_id and b.blocked_id = new.following_id)
         or (b.blocker_id = new.following_id and b.blocked_id = new.follower_id)
    ) then
      insert into public.friendships (user_one, user_two)
      values (least(new.follower_id, new.following_id),
              greatest(new.follower_id, new.following_id))
      on conflict (user_one, user_two) do nothing;
    end if;
    return new;
  end if;

  if tg_op = 'DELETE' then
    if not exists (
      select 1 from public.user_follows f
      where f.follower_id = old.follower_id
        and f.following_id = old.following_id
    ) or not exists (
      select 1 from public.user_follows reverse_follow
      where reverse_follow.follower_id = old.following_id
        and reverse_follow.following_id = old.follower_id
    ) then
      delete from public.friendships
      where user_one = least(old.follower_id, old.following_id)
        and user_two = greatest(old.follower_id, old.following_id);
    end if;
    return old;
  end if;
  return null;
end;
$$;
revoke all on function public.sync_friendship_from_follow() from public, anon, authenticated;
