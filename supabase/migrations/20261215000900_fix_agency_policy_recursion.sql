-- Break the circular agencies <-> agency_members SELECT-policy dependency.
create or replace function public.zoonl_is_active_topup_agent_for_agency(p_agency_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, auth
as $$
  select exists (
    select 1
    from public.agency_members am
    where am.agency_id = p_agency_id
      and am.user_id = auth.uid()
      and am.member_status = 'active'
      and am.is_topup_agent = true
  );
$$;

revoke all on function public.zoonl_is_active_topup_agent_for_agency(uuid) from public, anon;
grant execute on function public.zoonl_is_active_topup_agent_for_agency(uuid) to authenticated;

drop policy if exists "Read owner or assigned topup agency rows only" on public.agencies;
create policy "Read owner or assigned topup agency rows only"
on public.agencies for select to authenticated
using (
  owner_id = auth.uid()
  or public.zoonl_is_active_topup_agent_for_agency(id)
);
