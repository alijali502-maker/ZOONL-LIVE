drop policy if exists "Read own agency rows only" on public.agencies;
create policy "Read owner or assigned topup agency rows only"
on public.agencies
for select
to authenticated
using (
  owner_id = (select auth.uid())
  or exists (
    select 1 from public.agency_members am
    where am.agency_id = agencies.id
      and am.user_id = (select auth.uid())
      and am.member_status = 'active'
      and am.is_topup_agent = true
  )
);
