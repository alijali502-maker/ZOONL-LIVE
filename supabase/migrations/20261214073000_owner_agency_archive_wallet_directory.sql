create table if not exists public.agency_monthly_statements (
  id uuid primary key default gen_random_uuid(),
  agency_id uuid not null references public.agencies(id) on delete cascade,
  agency_owner_id uuid not null references auth.users(id) on delete cascade,
  month_start date not null,
  storage_path text not null,
  file_name text not null,
  totals jsonb not null default '{}'::jsonb,
  uploaded_at timestamptz not null default now(),
  unique (agency_id, month_start)
);
create index if not exists agency_monthly_statements_owner_month_idx
  on public.agency_monthly_statements (agency_owner_id, month_start desc);
alter table public.agency_monthly_statements enable row level security;
revoke all on public.agency_monthly_statements from anon;
grant select, insert, update on public.agency_monthly_statements to authenticated;
drop policy if exists agency_statements_read_owner_or_agency on public.agency_monthly_statements;
create policy agency_statements_read_owner_or_agency
on public.agency_monthly_statements for select to authenticated
using (public.is_zoonl_owner() or agency_owner_id = (select auth.uid()));
drop policy if exists agency_statements_insert_agency_owner on public.agency_monthly_statements;
create policy agency_statements_insert_agency_owner
on public.agency_monthly_statements for insert to authenticated
with check (
  agency_owner_id = (select auth.uid())
  and exists (select 1 from public.agencies a where a.id = agency_id and a.owner_id = (select auth.uid()))
  and storage_path like ((select auth.uid())::text || '/agency-statements/%')
);
drop policy if exists agency_statements_update_agency_owner on public.agency_monthly_statements;
create policy agency_statements_update_agency_owner
on public.agency_monthly_statements for update to authenticated
using (
  agency_owner_id = (select auth.uid())
  and exists (select 1 from public.agencies a where a.id = agency_id and a.owner_id = (select auth.uid()))
)
with check (
  agency_owner_id = (select auth.uid())
  and exists (select 1 from public.agencies a where a.id = agency_id and a.owner_id = (select auth.uid()))
  and storage_path like ((select auth.uid())::text || '/agency-statements/%')
);

create or replace function public.get_owner_user_financial_detail(p_zoonl_id text)
returns jsonb language plpgsql stable security definer
set search_path = 'pg_catalog','public','auth'
as $$
declare v_uid uuid; v_result jsonb;
begin
  if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  select upp.user_id into v_uid from public.user_public_profiles upp
  where upp.zoonl_id = trim(p_zoonl_id) limit 1;
  if v_uid is null then raise exception 'ZOONL_USER_NOT_FOUND'; end if;
  select jsonb_build_object(
    'user',jsonb_build_object(
      'user_id',p.id,'zoonl_id',upp.zoonl_id,
      'display_name',coalesce(upp.display_name,p.display_name,p.username),
      'username',p.username,'country',coalesce(upp.country,p.country),
      'is_verified',coalesce(upp.is_verified,p.is_verified,false),
      'created_at',p.created_at,'is_restricted',coalesce(r.is_active,false),
      'restriction_reason',r.reason
    ),
    'wallet',coalesce((select jsonb_build_object('coins',w.coins,'diamonds',w.diamonds,'updated_at',w.updated_at)
      from public.wallets w where w.user_id=v_uid),jsonb_build_object('coins',0,'diamonds',0)),
    'transactions',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',x.id,'transaction_type',x.transaction_type,'currency',x.currency,
        'amount',x.amount,'description',x.description,'created_at',x.created_at,
        'agency_name',x.agency_name,'official_topup_id',x.official_topup_id,
        'agent_zoonl_id',x.agent_zoonl_id,'amount_usd',x.amount_usd,'coins_per_usd',x.coins_per_usd
      ) order by x.created_at desc)
      from (
        select wt.id,wt.transaction_type,wt.currency,wt.amount,wt.description,wt.created_at,
          coalesce(tat.agency_name_snapshot,a.agency_name) agency_name,
          tat.official_topup_id,aupp.zoonl_id agent_zoonl_id,tat.amount_usd,tat.coins_per_usd
        from public.wallet_transactions wt
        left join public.topup_agent_transactions tat on tat.wallet_transaction_id=wt.id
        left join public.agencies a on a.id=tat.agency_id
        left join public.user_public_profiles aupp on aupp.user_id=tat.agent_user_id
        where wt.user_id=v_uid order by wt.created_at desc limit 200
      ) x
    ),'[]'::jsonb)
  ) into v_result
  from public.profiles p
  left join public.user_public_profiles upp on upp.user_id=p.id
  left join public.zoonl_user_restrictions r on r.user_id=p.id
  where p.id=v_uid;
  return v_result;
end;
$$;
revoke all on function public.get_owner_user_financial_detail(text) from public,anon;
grant execute on function public.get_owner_user_financial_detail(text) to authenticated;

create or replace function public.get_owner_wallet_directory()
returns jsonb language plpgsql stable security definer
set search_path = 'pg_catalog','public','auth'
as $$
declare v_rows jsonb;
begin
  if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id',w.user_id,'zoonl_id',upp.zoonl_id,
    'display_name',coalesce(upp.display_name,p.display_name,p.username,'ZOONL User'),
    'username',p.username,'country',coalesce(upp.country,p.country),
    'coins',w.coins,'diamonds',w.diamonds,'updated_at',w.updated_at
  ) order by w.coins desc),'[]'::jsonb)
  into v_rows
  from public.wallets w
  left join public.profiles p on p.id=w.user_id
  left join public.user_public_profiles upp on upp.user_id=w.user_id;
  return v_rows;
end;
$$;
revoke all on function public.get_owner_wallet_directory() from public,anon;
grant execute on function public.get_owner_wallet_directory() to authenticated;


create or replace function public.owner_set_agency_commission(
  p_agency_id uuid,
  p_commission_percent numeric
)
returns jsonb
language plpgsql
security definer
set search_path = 'pg_catalog','public','auth'
as $$
declare
  v_commission numeric(5,2);
begin
  if auth.uid() is null or not public.is_zoonl_owner() then
    raise exception 'OWNER_ONLY';
  end if;
  if p_commission_percent is null or p_commission_percent < 0 or p_commission_percent > 100 then
    raise exception 'INVALID_COMMISSION_PERCENT';
  end if;
  v_commission := round(p_commission_percent,2);
  update public.agencies
  set commission_percent = v_commission
  where id = p_agency_id;
  if not found then raise exception 'AGENCY_NOT_FOUND'; end if;
  insert into public.admin_audit_logs(admin_id,action_type,target_table,target_id,action_details)
  values(auth.uid(),'agency_commission_changed','agencies',p_agency_id,
    jsonb_build_object('commission_percent',v_commission));
  return jsonb_build_object('success',true,'agency_id',p_agency_id,'commission_percent',v_commission);
end;
$$;
revoke all on function public.owner_set_agency_commission(uuid,numeric) from public,anon;
grant execute on function public.owner_set_agency_commission(uuid,numeric) to authenticated;
