create or replace function public.can_follow_user(target_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid() is not null
     and target_user is not null
     and target_user <> auth.uid()
     and not exists (
       select 1 from public.user_blocks b
       where (b.blocker_id = auth.uid() and b.blocked_id = target_user)
          or (b.blocker_id = target_user and b.blocked_id = auth.uid())
     );
$$;
revoke all on function public.can_follow_user(uuid) from public, anon;
grant execute on function public.can_follow_user(uuid) to authenticated;

drop policy if exists "Users follow from their own account" on public.user_follows;
create policy "Users follow from their own account"
on public.user_follows
for insert to authenticated
with check (
  follower_id = (select auth.uid())
  and public.can_follow_user(following_id)
);
