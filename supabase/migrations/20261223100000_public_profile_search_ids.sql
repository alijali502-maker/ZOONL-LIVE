create or replace function public.get_public_profile_search_ids(p_user_ids uuid[])
returns table(user_id uuid, public_id text, role_label text)
language sql stable security definer
set search_path = pg_catalog, public
as $$
  select u.user_id,
    coalesce(
      (select am.official_topup_id::text from public.agency_members am
       join public.agencies a on a.id = am.agency_id
       where am.user_id = u.user_id and am.is_topup_agent = true
         and am.member_status = 'active' and a.agency_status = 'approved'
         and a.agency_type in ('topup','both')
       order by am.joined_at desc limit 1),
      (select nullif(ar.official_admin_id,'') from public.admin_roles ar
       where ar.user_id = u.user_id and ar.is_active = true
       order by ar.created_at desc limit 1),
      (select coalesce(nullif(a.agency_code,''),nullif(a.official_topup_number,''))
       from public.agencies a where a.owner_id = u.user_id and a.agency_status = 'approved'
       order by a.created_at desc limit 1)
    ) as public_id,
    case
      when exists (select 1 from public.agency_members am join public.agencies a on a.id=am.agency_id
        where am.user_id=u.user_id and am.is_topup_agent=true and am.member_status='active'
          and a.agency_status='approved' and a.agency_type in ('topup','both')) then 'OFFICIAL TOP-UP AGENT'
      when exists (select 1 from public.admin_roles ar where ar.user_id=u.user_id and ar.is_active=true) then 'OFFICIAL ADMIN'
      when exists (select 1 from public.agencies a where a.owner_id=u.user_id and a.agency_status='approved') then 'OFFICIAL AGENCY'
      else null
    end as role_label
  from unnest(coalesce(p_user_ids, array[]::uuid[])) as u(user_id);
$$;
revoke all on function public.get_public_profile_search_ids(uuid[]) from public;
grant execute on function public.get_public_profile_search_ids(uuid[]) to authenticated;