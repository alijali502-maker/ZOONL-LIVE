create table if not exists public.profile_visits (
  profile_id uuid not null references auth.users(id) on delete cascade,
  visitor_id uuid not null references auth.users(id) on delete cascade,
  first_visited_at timestamptz not null default now(),
  last_visited_at timestamptz not null default now(),
  visit_count bigint not null default 1,
  primary key (profile_id, visitor_id),
  constraint profile_visits_not_self check (profile_id <> visitor_id)
);
alter table public.profile_visits enable row level security;
revoke all on table public.profile_visits from anon, authenticated;
create or replace function public.record_profile_visit(p_profile_id uuid)
returns bigint language plpgsql security definer set search_path = '' as $$
declare v_visitor_id uuid := auth.uid(); v_count bigint;
begin
  if v_visitor_id is null then raise exception 'Authentication required'; end if;
  if p_profile_id is null then raise exception 'Profile id is required'; end if;
  if v_visitor_id <> p_profile_id then
    insert into public.profile_visits(profile_id, visitor_id) values (p_profile_id, v_visitor_id)
    on conflict (profile_id, visitor_id) do update set last_visited_at = now(),
      visit_count = public.profile_visits.visit_count + 1;
  end if;
  select count(*) into v_count from public.profile_visits where profile_id = p_profile_id;
  return coalesce(v_count, 0);
end; $$;
create or replace function public.get_profile_visit_count(p_profile_id uuid)
returns bigint language sql stable security definer set search_path = '' as $$
  select count(*)::bigint from public.profile_visits where profile_id = p_profile_id;
$$;
revoke all on function public.record_profile_visit(uuid) from public, anon;
revoke all on function public.get_profile_visit_count(uuid) from public, anon;
grant execute on function public.record_profile_visit(uuid) to authenticated;
grant execute on function public.get_profile_visit_count(uuid) to authenticated;