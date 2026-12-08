alter table public.user_public_profiles
  add column if not exists display_name text,
  add column if not exists country text,
  add column if not exists profile_background_url text,
  add column if not exists user_level integer not null default 1,
  add column if not exists wealth_level integer not null default 1,
  add column if not exists talent_level integer not null default 1,
  add column if not exists is_verified boolean not null default false,
  add column if not exists last_seen_at timestamptz;

create or replace function public.sync_zoonl_public_profile_from_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.user_public_profiles
    (user_id, zoonl_id, username, avatar_url, bio, display_name, country,
     profile_background_url, user_level, wealth_level, talent_level, is_verified)
  values
    (new.id,
     nextval('public.zoonl_numeric_id_seq'::regclass)::text,
     'user_' || left(replace(new.id::text, '-', ''), 12),
     new.avatar_url,
     coalesce(new.bio, ''),
     new.display_name,
     new.country,
     new.profile_background_url,
     coalesce(new.user_level, 1),
     coalesce(new.wealth_level, 1),
     coalesce(new.talent_level, 1),
     coalesce(new.is_verified, false))
  on conflict (user_id) do update
    set avatar_url = excluded.avatar_url,
        bio = excluded.bio,
        display_name = excluded.display_name,
        country = excluded.country,
        profile_background_url = excluded.profile_background_url,
        user_level = excluded.user_level,
        wealth_level = excluded.wealth_level,
        talent_level = excluded.talent_level,
        is_verified = excluded.is_verified;
  return new;
end;
$$;

drop trigger if exists trg_sync_zoonl_public_profile_from_profile on public.profiles;
create trigger trg_sync_zoonl_public_profile_from_profile
after insert or update on public.profiles
for each row execute function public.sync_zoonl_public_profile_from_profile();

update public.user_public_profiles upp
set display_name = p.display_name,
    country = p.country,
    avatar_url = p.avatar_url,
    bio = coalesce(p.bio, ''),
    profile_background_url = p.profile_background_url,
    user_level = coalesce(p.user_level, 1),
    wealth_level = coalesce(p.wealth_level, 1),
    talent_level = coalesce(p.talent_level, 1),
    is_verified = coalesce(p.is_verified, false)
from public.profiles p
where p.id = upp.user_id;

create or replace function public.touch_zoonl_presence()
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_seen_at timestamptz := now();
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;
  update public.user_public_profiles
     set last_seen_at = v_seen_at
   where user_id = v_user_id;
  return v_seen_at;
end;
$$;

revoke all on function public.touch_zoonl_presence() from public, anon;
grant execute on function public.touch_zoonl_presence() to authenticated;

create or replace function public.search_zoonl_users(p_query text)
returns table (
  user_id uuid,
  zoonl_id text,
  username text,
  display_name text,
  avatar_url text,
  bio text,
  country text,
  profile_background_url text,
  user_level integer,
  wealth_level integer,
  talent_level integer,
  is_verified boolean,
  registered_at timestamptz,
  last_seen_at timestamptz,
  is_online boolean,
  is_live boolean,
  follower_count bigint,
  following_count bigint,
  friend_count bigint,
  bag_count bigint,
  badge_count bigint,
  is_following boolean,
  is_followed_by boolean,
  is_friend boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  with q as (
    select nullif(btrim(coalesce(p_query, '')), '') as value
  )
  select
    upp.user_id,
    upp.zoonl_id,
    upp.username,
    coalesce(nullif(upp.display_name, ''), upp.username) as display_name,
    upp.avatar_url,
    upp.bio,
    upp.country,
    upp.profile_background_url,
    upp.user_level,
    upp.wealth_level,
    upp.talent_level,
    upp.is_verified,
    upp.created_at as registered_at,
    upp.last_seen_at,
    coalesce(upp.last_seen_at >= now() - interval '2 minutes', false) as is_online,
    exists (
      select 1 from public.live_rooms lr
      where lr.owner_id = upp.user_id and lr.is_live = true
    ) as is_live,
    (select count(*) from public.user_follows f where f.following_id = upp.user_id) as follower_count,
    (select count(*) from public.user_follows f where f.follower_id = upp.user_id) as following_count,
    (select count(*) from public.friendships fr
      where fr.user_one = upp.user_id or fr.user_two = upp.user_id) as friend_count,
    (select count(*) from public.zoonl_live_user_baggage b
      where b.user_id = upp.user_id and b.project_name = 'ZOONL LIVE') as bag_count,
    (select count(*) from public.zoonl_live_user_baggage b
      where b.user_id = upp.user_id and b.project_name = 'ZOONL LIVE'
        and b.item_type = 'ID_BADGE') as badge_count,
    exists (select 1 from public.user_follows f
      where f.follower_id = auth.uid() and f.following_id = upp.user_id) as is_following,
    exists (select 1 from public.user_follows f
      where f.follower_id = upp.user_id and f.following_id = auth.uid()) as is_followed_by,
    exists (select 1 from public.friendships fr
      where fr.user_one = least(auth.uid(), upp.user_id)
        and fr.user_two = greatest(auth.uid(), upp.user_id)) as is_friend
  from public.user_public_profiles upp, q
  where auth.uid() is not null
    and q.value is not null
    and (
      upp.zoonl_id = q.value
      or upp.username ilike '%' || q.value || '%'
      or coalesce(upp.display_name, '') ilike '%' || q.value || '%'
    )
  order by
    case when upp.zoonl_id = q.value then 0
         when lower(upp.username) = lower(q.value) then 1
         else 2 end,
    upp.created_at desc
  limit 25;
$$;

revoke all on function public.search_zoonl_users(text) from public, anon;
grant execute on function public.search_zoonl_users(text) to authenticated;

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
      where f.follower_id = old.following_id
        and f.following_id = old.follower_id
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

drop trigger if exists trg_friendship_from_follow_insert on public.user_follows;
create trigger trg_friendship_from_follow_insert
after insert on public.user_follows
for each row execute function public.sync_friendship_from_follow();

drop trigger if exists trg_friendship_from_follow_delete on public.user_follows;
create trigger trg_friendship_from_follow_delete
after delete on public.user_follows
for each row execute function public.sync_friendship_from_follow();

drop policy if exists "Users follow from their own account" on public.user_follows;
create policy "Users follow from their own account"
on public.user_follows
for insert to authenticated
with check (
  follower_id = (select auth.uid())
  and follower_id <> following_id
  and not exists (
    select 1 from public.user_blocks b
    where (b.blocker_id = follower_id and b.blocked_id = following_id)
       or (b.blocker_id = following_id and b.blocked_id = follower_id)
  )
);
