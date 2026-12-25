drop policy if exists "Read approved agencies" on public.agencies;
drop policy if exists "Owner reads all agencies" on public.agencies;
create policy "Read own agency rows only" on public.agencies for select to authenticated
using (owner_id = (select auth.uid()) or exists (
  select 1 from public.agency_members am where am.agency_id = agencies.id
    and am.user_id = (select auth.uid()) and am.member_status = 'active'
));

create or replace function public.get_public_official_agencies(p_agency_type text)
returns table (
  agency_id uuid, agency_name text, agency_code text, agency_type text, country text,
  agency_whatsapp text, owner_zoonl_id text, owner_display_name text, owner_avatar_url text
)
language sql stable security definer set search_path = pg_catalog, public
as $function$
  select a.id, a.agency_name, a.agency_code, a.agency_type, a.country,
    coalesce(nullif(a.official_whatsapp_number, ''),
      nullif(a.contact_details->>'whatsapp', ''),
      nullif(a.contact_details->>'phone', '')),
    upp.zoonl_id,
    coalesce(nullif(upp.display_name, ''), nullif(upp.username, ''), a.agency_name),
    upp.avatar_url
  from public.agencies a
  left join public.user_public_profiles upp on upp.user_id = a.owner_id
  where a.agency_status = 'approved'
    and p_agency_type in ('host', 'topup')
    and (a.agency_type = 'both'
      or (p_agency_type = 'host' and a.agency_type = 'streamer')
      or (p_agency_type = 'topup' and a.agency_type = 'topup'))
  order by a.created_at desc;
$function$;
revoke all on function public.get_public_official_agencies(text) from public;
grant execute on function public.get_public_official_agencies(text) to anon, authenticated;
