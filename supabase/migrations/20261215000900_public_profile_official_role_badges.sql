-- Public-facing role badges only. Never exposes Supabase UUIDs or private permission rows.
create or replace function public.get_public_profile_official_badges(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog, public
as $function$
  select jsonb_build_object(
    'admin', (
      select jsonb_build_object('label','ZOONL LIVE • OFFICIAL ADMIN','public_id',nullif(ar.official_admin_id,''))
      from public.admin_roles ar
      where ar.user_id=p_user_id and ar.is_active=true
      order by ar.created_at desc limit 1
    ),
    'agency', (
      select jsonb_build_object('label','ZOONL LIVE • OFFICIAL AGENCY','public_id',coalesce(nullif(a.agency_code,''),nullif(a.official_topup_number,'')),'agency_name',a.agency_name)
      from public.agencies a
      where a.owner_id=p_user_id and a.agency_status='approved'
      order by a.created_at desc limit 1
    )
  );
$function$;
revoke all on function public.get_public_profile_official_badges(uuid) from public;
grant execute on function public.get_public_profile_official_badges(uuid) to anon, authenticated;
