create or replace function public.search_zoonl_users(p_query text)
returns table (
  user_id uuid, zoonl_id text, username text, display_name text, avatar_url text,
  bio text, country text, profile_background_url text, user_level integer,
  wealth_level integer, talent_level integer, is_verified boolean,
  registered_at timestamptz, last_seen_at timestamptz, is_online boolean,
  is_live boolean, follower_count bigint, following_count bigint,
  friend_count bigint, bag_count bigint, badge_count bigint,
  is_following boolean, is_followed_by boolean, is_friend boolean
)
language sql stable security definer
set search_path = ''
as $function$
  with q as (select nullif(btrim(coalesce(p_query, '')), '') as value)
  select
    upp.user_id, upp.zoonl_id, upp.username,
    coalesce(nullif(upp.display_name, ''), upp.username),
    upp.avatar_url, upp.bio, upp.country, upp.profile_background_url,
    upp.user_level, upp.wealth_level, upp.talent_level, upp.is_verified,
    upp.created_at, upp.last_seen_at,
    coalesce(upp.last_seen_at >= now() - interval '2 minutes', false),
    exists (select 1 from public.live_rooms lr where lr.owner_id = upp.user_id and lr.is_live = true),
    (select count(*) from public.user_follows f where f.following_id = upp.user_id),
    (select count(*) from public.user_follows f where f.follower_id = upp.user_id),
    (select count(*) from public.user_follows f where f.follower_id = upp.user_id
      and exists (select 1 from public.user_follows rf where rf.follower_id = f.following_id and rf.following_id = upp.user_id)),
    (select count(*) from public.zoonl_live_user_baggage b where b.user_id = upp.user_id and b.project_name = 'ZOONL LIVE'),
    (select count(*) from public.zoonl_live_user_baggage b where b.user_id = upp.user_id and b.project_name = 'ZOONL LIVE' and b.item_type = 'ID_BADGE'),
    exists (select 1 from public.user_follows f where f.follower_id = auth.uid() and f.following_id = upp.user_id),
    exists (select 1 from public.user_follows f where f.follower_id = upp.user_id and f.following_id = auth.uid()),
    (exists (select 1 from public.user_follows f where f.follower_id = auth.uid() and f.following_id = upp.user_id)
     and exists (select 1 from public.user_follows f where f.follower_id = upp.user_id and f.following_id = auth.uid()))
  from public.user_public_profiles upp, q
  where auth.uid() is not null and q.value is not null
    and (
      upp.username ilike '%' || q.value || '%'
      or coalesce(upp.display_name, '') ilike '%' || q.value || '%'
      or exists (select 1 from public.admin_roles ar where ar.user_id = upp.user_id and ar.is_active = true and ar.official_admin_id = q.value)
      or exists (select 1 from public.agency_members am join public.agencies a on a.id = am.agency_id
        where am.user_id = upp.user_id and am.is_topup_agent = true and am.member_status = 'active'
          and am.official_topup_id::text = q.value and a.agency_status = 'approved')
      or exists (select 1 from public.agencies a where a.owner_id = upp.user_id and a.agency_status = 'approved'
        and (a.agency_code = q.value or a.official_topup_number = q.value))
    )
  order by case
    when exists (select 1 from public.admin_roles ar where ar.user_id = upp.user_id and ar.is_active = true and ar.official_admin_id = q.value) then 0
    when exists (select 1 from public.agency_members am join public.agencies a on a.id = am.agency_id
      where am.user_id = upp.user_id and am.is_topup_agent = true and am.member_status = 'active'
        and am.official_topup_id::text = q.value and a.agency_status = 'approved') then 0
    when exists (select 1 from public.agencies a where a.owner_id = upp.user_id and a.agency_status = 'approved'
      and (a.agency_code = q.value or a.official_topup_number = q.value)) then 0
    when lower(upp.username) = lower(q.value) then 1 else 2 end,
    upp.created_at desc
  limit 25;
$function$;
