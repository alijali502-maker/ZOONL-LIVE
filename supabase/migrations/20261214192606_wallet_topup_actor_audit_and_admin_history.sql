alter table public.wallet_transactions
  add column if not exists actor_user_id uuid references auth.users(id) on delete set null;
create index if not exists wallet_transactions_actor_created_idx
  on public.wallet_transactions(actor_user_id, created_at desc)
  where transaction_type in ('owner_topup','admin_topup');

create or replace function public.add_zoonl_coins(
  p_zoonl_id text,
  p_amount bigint,
  p_description text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth'
as $function$
declare
  v_actor uuid:=auth.uid();
  v_owner uuid;
  v_target uuid;
  v_current_coins bigint;
  v_new_balance bigint;
  v_transaction_type text;
  v_max_per_tx bigint;
  v_daily_limit bigint;
  v_daily_used bigint;
  v_source_label text;
begin
  if v_actor is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_zoonl_id is null or btrim(p_zoonl_id)!~'^[0-9]+$' then raise exception 'INVALID_ZOONL_ID'; end if;
  if p_amount is null or p_amount<=0 then raise exception 'INVALID_COIN_AMOUNT'; end if;

  select owner_user_id into v_owner from public.owner_control_settings where id=1;
  if v_owner is null then raise exception 'OWNER_NOT_CONFIGURED'; end if;

  if public.is_zoonl_owner() then
    v_transaction_type:='owner_topup';
    v_source_label:='Owner';
  else
    select max_coins_per_transaction,daily_coin_limit
      into v_max_per_tx,v_daily_limit
      from public.owner_admin_permissions
     where admin_user_id=v_actor
       and permission_key='manage_topups'
       and is_allowed=true
       and granted_by=v_owner
     for update;
    if not found then raise exception 'TOPUP_PERMISSION_DENIED'; end if;
    if v_max_per_tx is null or v_daily_limit is null or v_max_per_tx<=0 or v_daily_limit<=0 then
      raise exception 'ADMIN_TOPUP_LIMITS_NOT_CONFIGURED';
    end if;
    if p_amount>v_max_per_tx then raise exception 'ADMIN_PER_TRANSACTION_LIMIT_EXCEEDED'; end if;

    insert into public.admin_topup_usage(admin_user_id,usage_date,coins_added)
    values(v_actor,current_date,0)
    on conflict(admin_user_id,usage_date) do nothing;
    select coins_added into v_daily_used
      from public.admin_topup_usage
     where admin_user_id=v_actor and usage_date=current_date
     for update;
    if coalesce(v_daily_used,0)+p_amount>v_daily_limit then
      raise exception 'ADMIN_DAILY_TOPUP_LIMIT_EXCEEDED';
    end if;
    update public.admin_topup_usage
       set coins_added=coins_added+p_amount,updated_at=now()
     where admin_user_id=v_actor and usage_date=current_date;
    v_transaction_type:='admin_topup';
    v_source_label:='Authorized Admin';
  end if;

  select user_id into v_target
    from public.user_public_profiles
   where zoonl_id=btrim(p_zoonl_id);
  if v_target is null then raise exception 'TARGET_USER_NOT_FOUND'; end if;

  insert into public.wallets(user_id) values(v_target)
  on conflict(user_id) do nothing;
  select coins into v_current_coins from public.wallets where user_id=v_target for update;
  if v_current_coins is null then raise exception 'WALLET_NOT_FOUND'; end if;
  if v_current_coins::numeric+p_amount::numeric>9223372036854775807::numeric then
    raise exception 'COIN_BALANCE_LIMIT_EXCEEDED';
  end if;
  v_new_balance:=v_current_coins+p_amount;
  update public.wallets set coins=v_new_balance,updated_at=now() where user_id=v_target;

  insert into public.wallet_transactions(user_id,transaction_type,currency,amount,description,actor_user_id)
  values(v_target,v_transaction_type,'coins',p_amount,
    coalesce(nullif(btrim(p_description),''),'ZOONL LIVE • '||upper(v_source_label)||' TOP-UP'),v_actor);

  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(
    v_target,
    'ZOONL LIVE • '||v_source_label||' Top-up Received',
    p_amount::text||' coins were credited directly to your wallet by the '||v_source_label||'.',
    case when v_transaction_type='owner_topup' then 'owner_topup_received' else 'admin_topup_received' end,
    null,
    false
  );

  return jsonb_build_object(
    'success',true,'zoonl_id',btrim(p_zoonl_id),
    'coins_added',p_amount,'new_balance',v_new_balance,
    'transaction_type',v_transaction_type,
    'admin_max_per_transaction',case when v_transaction_type='admin_topup' then v_max_per_tx else null end,
    'admin_daily_limit',case when v_transaction_type='admin_topup' then v_daily_limit else null end
  );
end;
$function$;

create or replace function public.admin_list_my_direct_topup_history(p_limit integer default 100)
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
  if v_uid is null or not public.is_zoonl_admin_allowed('manage_topups') then
    raise exception 'TOPUP_PERMISSION_DENIED';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', wt.id,
    'user_id', wt.user_id,
    'display_name', coalesce(p.display_name, upp.display_name, upp.username, 'ZOONL User'),
    'zoonl_id', upp.zoonl_id,
    'transaction_type', wt.transaction_type,
    'amount', wt.amount,
    'currency', wt.currency,
    'description', wt.description,
    'created_at', wt.created_at
  ) order by wt.created_at desc), '[]'::jsonb)
  into v_rows
  from (
    select * from public.wallet_transactions
    where actor_user_id = v_uid and transaction_type = 'admin_topup'
    order by created_at desc
    limit greatest(1, least(coalesce(p_limit,100),500))
  ) wt
  left join public.profiles p on p.id = wt.user_id
  left join public.user_public_profiles upp on upp.user_id = wt.user_id;
  return v_rows;
end;
$$;
revoke all on function public.admin_list_my_direct_topup_history(integer) from public, anon;
grant execute on function public.admin_list_my_direct_topup_history(integer) to authenticated;
