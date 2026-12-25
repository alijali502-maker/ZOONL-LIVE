create table if not exists public.topup_agent_stock_ledger (
  id uuid primary key default gen_random_uuid(),
  agency_member_id uuid not null references public.agency_members(id) on delete restrict,
  agency_id uuid not null references public.agencies(id) on delete restrict,
  actor_user_id uuid not null references auth.users(id) on delete restrict,
  actor_role text not null check (actor_role in ('owner','admin')),
  coins_added bigint not null check (coins_added > 0),
  balance_after bigint not null check (balance_after >= 0),
  created_at timestamptz not null default now()
);
create index if not exists topup_agent_stock_ledger_member_created_idx
  on public.topup_agent_stock_ledger(agency_member_id, created_at desc);
alter table public.topup_agent_stock_ledger enable row level security;
revoke all on public.topup_agent_stock_ledger from anon, authenticated;

create or replace function public.capture_topup_agent_stock_allocation()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_actor uuid := auth.uid();
  v_role text;
begin
  if new.topup_balance_coins > coalesce(old.topup_balance_coins, 0) then
    if v_actor is null then
      raise exception 'TOPUP_ALLOCATION_ACTOR_REQUIRED';
    end if;
    if public.is_zoonl_owner() then
      v_role := 'owner';
    elsif public.is_zoonl_admin_allowed('manage_topups') then
      v_role := 'admin';
    else
      raise exception 'TOPUP_ALLOCATION_PERMISSION_DENIED';
    end if;
    insert into public.topup_agent_stock_ledger(
      agency_member_id, agency_id, actor_user_id, actor_role, coins_added, balance_after
    ) values (
      new.id, new.agency_id, v_actor, v_role,
      new.topup_balance_coins - coalesce(old.topup_balance_coins, 0),
      new.topup_balance_coins
    );
  end if;
  return new;
end;
$$;

drop trigger if exists trg_capture_topup_agent_stock_allocation on public.agency_members;
create trigger trg_capture_topup_agent_stock_allocation
after update of topup_balance_coins on public.agency_members
for each row execute function public.capture_topup_agent_stock_allocation();

create or replace function public.get_my_topup_stock_allocation_history(p_limit integer default 100)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_rows jsonb;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not public.is_zoonl_owner() and not public.is_zoonl_admin_allowed('manage_topups') then
    raise exception 'TOPUP_PERMISSION_DENIED';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', l.id,
    'agency_member_id', l.agency_member_id,
    'agency_id', l.agency_id,
    'agency_name', a.agency_name,
    'agent_name', coalesce(p.display_name, upp.display_name, upp.username, 'Top-up Agent'),
    'agent_zoonl_id', upp.zoonl_id,
    'official_topup_id', am.official_topup_id,
    'actor_role', l.actor_role,
    'coins_added', l.coins_added,
    'balance_after', l.balance_after,
    'created_at', l.created_at
  ) order by l.created_at desc), '[]'::jsonb)
  into v_rows
  from public.topup_agent_stock_ledger l
  join public.agency_members am on am.id = l.agency_member_id
  join public.agencies a on a.id = l.agency_id
  left join public.profiles p on p.id = am.user_id
  left join public.user_public_profiles upp on upp.user_id = am.user_id
  where public.is_zoonl_owner() or l.actor_user_id = v_uid;
  return v_rows;
end;
$$;
revoke all on function public.get_my_topup_stock_allocation_history(integer) from public, anon;
grant execute on function public.get_my_topup_stock_allocation_history(integer) to authenticated;
