-- Restore numeric ZOONL ID search and expose public profile social sections safely.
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
language sql stable security definer set search_path = ''
as $function$
  with q as (select nullif(btrim(coalesce(p_query, '')), '') as value)
  select upp.user_id, upp.zoonl_id, upp.username, coalesce(nullif(upp.display_name, ''), upp.username),
    upp.avatar_url, upp.bio, upp.country, upp.profile_background_url,
    upp.user_level, upp.wealth_level, upp.talent_level, upp.is_verified,
    upp.created_at, upp.last_seen_at,
    coalesce(upp.last_seen_at >= now() - interval '2 minutes', false),
    exists(select 1 from public.live_rooms lr where lr.owner_id=upp.user_id and lr.is_live=true),
    (select count(*) from public.user_follows f where f.following_id=upp.user_id),
    (select count(*) from public.user_follows f where f.follower_id=upp.user_id),
    (select count(*) from public.user_follows f where f.follower_id=upp.user_id
      and exists(select 1 from public.user_follows rf where rf.follower_id=f.following_id and rf.following_id=upp.user_id)),
    (select count(*) from public.zoonl_live_user_baggage b where b.user_id=upp.user_id and b.project_name='ZOONL LIVE' and (b.expires_at is null or b.expires_at>now())),
    (select count(*) from public.zoonl_live_user_baggage b where b.user_id=upp.user_id and b.project_name='ZOONL LIVE' and b.item_type='ID_BADGE' and (b.expires_at is null or b.expires_at>now())),
    exists(select 1 from public.user_follows f where f.follower_id=auth.uid() and f.following_id=upp.user_id),
    exists(select 1 from public.user_follows f where f.follower_id=upp.user_id and f.following_id=auth.uid()),
    (exists(select 1 from public.user_follows f where f.follower_id=auth.uid() and f.following_id=upp.user_id)
     and exists(select 1 from public.user_follows f where f.follower_id=upp.user_id and f.following_id=auth.uid()))
  from public.user_public_profiles upp, q
  where auth.uid() is not null and q.value is not null
    and (upp.zoonl_id=q.value or lower(upp.username)=lower(q.value)
      or upp.username ilike '%'||q.value||'%' or coalesce(upp.display_name,'') ilike '%'||q.value||'%'
      or exists(select 1 from public.admin_roles ar where ar.user_id=upp.user_id and ar.is_active=true and ar.official_admin_id=q.value)
      or exists(select 1 from public.agency_members am join public.agencies a on a.id=am.agency_id
        where am.user_id=upp.user_id and am.is_topup_agent=true and am.member_status='active' and am.official_topup_id::text=q.value and a.agency_status='approved')
      or exists(select 1 from public.agencies a where a.owner_id=upp.user_id and a.agency_status='approved' and (a.agency_code=q.value or a.official_topup_number=q.value)))
  order by case when upp.zoonl_id=q.value then 0
    when exists(select 1 from public.admin_roles ar where ar.user_id=upp.user_id and ar.is_active=true and ar.official_admin_id=q.value) then 1
    when exists(select 1 from public.agency_members am join public.agencies a on a.id=am.agency_id
      where am.user_id=upp.user_id and am.is_topup_agent=true and am.member_status='active' and am.official_topup_id::text=q.value and a.agency_status='approved') then 1
    when lower(upp.username)=lower(q.value) then 2 else 3 end, upp.created_at desc
  limit 25;
$function$;

create or replace function public.get_public_user_connections(p_user_id uuid)
returns table(relation_type text,user_id uuid,zoonl_id text,username text,display_name text,avatar_url text,country text,bio text,user_level integer,wealth_level integer,talent_level integer,is_verified boolean)
language sql stable security definer set search_path=pg_catalog,public
as $$
  with allowed as (
    select 1 from public.user_public_profiles p
    where p.user_id=p_user_id and auth.uid() is not null
      and (p.user_id=auth.uid() or coalesce(p.follow_lists_private,false)=false)
  ), followers as (
    select f.follower_id person_id from public.user_follows f where f.following_id=p_user_id and exists(select 1 from allowed)
  ), following as (
    select f.following_id person_id from public.user_follows f where f.follower_id=p_user_id and exists(select 1 from allowed)
  ), rels as (
    select 'Followers'::text rel,person_id from followers
    union all select 'Following'::text,person_id from following
    union all select 'Friends'::text,f.person_id from followers f where exists(select 1 from following g where g.person_id=f.person_id)
  )
  select rels.rel,p.user_id,p.zoonl_id,p.username,p.display_name,p.avatar_url,p.country,p.bio,p.user_level,p.wealth_level,p.talent_level,p.is_verified
  from rels join public.user_public_profiles p on p.user_id=rels.person_id;
$$;
revoke all on function public.get_public_user_connections(uuid) from public,anon;
grant execute on function public.get_public_user_connections(uuid) to authenticated;

create or replace function public.get_public_user_bag(p_user_id uuid)
returns table(zoonl_item_code text,item_name text,item_type text,media_url text,is_animated_video boolean,is_equipped boolean,expires_at timestamptz)
language sql stable security definer set search_path=pg_catalog,public
as $$
  select c.zoonl_item_code,c.zoonl_item_name,c.item_type,c.media_url,c.is_animated_video,b.is_equipped,b.expires_at
  from public.zoonl_live_user_baggage b
  join public.zoonl_live_cosmetics c on c.project_name=b.project_name and c.zoonl_item_code=b.zoonl_item_code
  left join public.user_public_profiles upp on upp.user_id=p_user_id
  where auth.uid() is not null and b.user_id=p_user_id and b.project_name='ZOONL LIVE'
    and (b.expires_at is null or b.expires_at>now())
    and (p_user_id=auth.uid() or coalesce(upp.bag_is_private,false)=false)
  order by b.is_equipped desc,b.created_at desc;
$$;
revoke all on function public.get_public_user_bag(uuid) from public,anon;
grant execute on function public.get_public_user_bag(uuid) to authenticated;

create or replace function public.get_public_profile_search_ids(p_user_ids uuid[])
returns table(user_id uuid,public_id text,role_label text)
language sql stable security definer set search_path=pg_catalog,public
as $$
  select u.user_id,
    coalesce(
      (select am.official_topup_id::text from public.agency_members am join public.agencies a on a.id=am.agency_id
       where am.user_id=u.user_id and am.is_topup_agent=true and am.member_status='active' and a.agency_status='approved' and a.agency_type in ('topup','both') order by am.joined_at desc limit 1),
      (select nullif(ar.official_admin_id,'') from public.admin_roles ar where ar.user_id=u.user_id and ar.is_active=true order by ar.created_at desc limit 1),
      (select coalesce(nullif(a.agency_code,''),nullif(a.official_topup_number,'')) from public.agencies a where a.owner_id=u.user_id and a.agency_status='approved' order by a.created_at desc limit 1)),
    case
      when exists(select 1 from public.agency_members am join public.agencies a on a.id=am.agency_id where am.user_id=u.user_id and am.is_topup_agent=true and am.member_status='active' and a.agency_status='approved' and a.agency_type in ('topup','both')) then 'OFFICIAL TOP-UP AGENT'
      when exists(select 1 from public.admin_roles ar where ar.user_id=u.user_id and ar.is_active=true) then 'OFFICIAL ADMIN'
      when exists(select 1 from public.agencies a where a.owner_id=u.user_id and a.agency_status='approved') then 'OFFICIAL AGENCY'
      else null end
  from unnest(coalesce(p_user_ids,array[]::uuid[])) u(user_id)
  where auth.uid() is not null;
$$;
revoke all on function public.get_public_profile_search_ids(uuid[]) from public,anon;
grant execute on function public.get_public_profile_search_ids(uuid[]) to authenticated;

drop policy if exists "Read only public follow edges" on public.user_follows;
drop policy if exists "Public can read follow edges" on public.user_follows;
drop policy if exists "Users read own follow edges" on public.user_follows;
create policy "Users read own follow edges" on public.user_follows
for select to authenticated using (follower_id=auth.uid() or following_id=auth.uid());
