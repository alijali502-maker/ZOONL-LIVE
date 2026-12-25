-- Mirrors remote Supabase migration 20261214081030_automate_host_agency_platform_split_and_withdrawal_fee.sql

alter table public.withdrawal_requests
  add column if not exists fee_percent numeric(5,2) not null default 1,
  add column if not exists fee_amount numeric(18,2) not null default 0,
  add column if not exists net_amount numeric(18,2) not null default 0;
update public.withdrawal_requests set fee_percent=0,fee_amount=0,net_amount=amount
where net_amount=0 and amount>0;
create table if not exists public.zoonl_platform_earning_credits (
  ledger_id uuid primary key references public.zoonl_earning_ledger(id) on delete restrict,
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  gross_coins bigint not null, platform_coins bigint not null,
  platform_usd numeric(18,2) not null, created_at timestamptz not null default now()
);
alter table public.zoonl_platform_earning_credits enable row level security;
drop policy if exists "Owner reads platform earning credits" on public.zoonl_platform_earning_credits;
create policy "Owner reads platform earning credits" on public.zoonl_platform_earning_credits
for select to authenticated using (public.is_zoonl_owner());
revoke all on public.zoonl_platform_earning_credits from anon,authenticated;

CREATE OR REPLACE FUNCTION public.apply_zoonl_earning_ledger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare
  s public.zoonl_earning_settings%rowtype;
  a_id uuid;
  commission_pct numeric:=0;
  gross_coins bigint:=greatest(coalesce(new.creator_remuneration_earned,0),0);
  commission_coins bigint:=0;
  host_coins bigint:=0;
  platform_coins bigint:=0;
  gross_diamonds bigint:=0;
  commission_diamonds bigint:=0;
  host_diamonds bigint:=0;
  platform_diamonds bigint:=0;
  gross_usd numeric(18,2):=0;
  commission_usd numeric(18,2):=0;
  host_usd numeric(18,2):=0;
  platform_usd numeric(18,2):=0;
  ledger_id uuid;
  bonus_id uuid;
  event_day date:=(new.created_at at time zone 'UTC')::date;
  daily_coins bigint:=0;
begin
  if new.project_name<>'ZOONL LIVE' or new.status<>'ZOONL_LIVE_COMPLETED'
     or new.receiver_id is null or gross_coins<=0 then return new; end if;

  select * into s from public.zoonl_earning_settings where id=1;
  if coalesce(s.coins_per_usd,0)<=0 or coalesce(s.diamonds_per_usd,0)<=0 then
    raise exception 'ZOONL_CURRENCY_RATES_INVALID';
  end if;

  select ag.id into a_id
  from public.agency_members am
  join public.agencies ag on ag.id=am.agency_id
  where am.user_id=new.receiver_id and am.member_status='active'
    and am.joined_at<=new.created_at and ag.agency_status='approved'
    and ag.agency_type in ('streamer','both')
  order by am.joined_at desc limit 1;

  if a_id is not null then
    commission_pct:=10;
    commission_coins:=round(gross_coins*10/100.0)::bigint;
    host_coins:=round(gross_coins*70/100.0)::bigint;
    platform_coins:=greatest(0,gross_coins-host_coins-commission_coins);
  else
    commission_pct:=0;
    host_coins:=round(gross_coins*70/100.0)::bigint;
    commission_coins:=0;
    platform_coins:=greatest(0,gross_coins-host_coins);
  end if;

  gross_usd:=round(gross_coins::numeric/s.coins_per_usd,2);
  commission_usd:=round(commission_coins::numeric/s.coins_per_usd,2);
  host_usd:=round(host_coins::numeric/s.coins_per_usd,2);
  platform_usd:=round(platform_coins::numeric/s.coins_per_usd,2);

  gross_diamonds:=round(gross_coins::numeric/s.coins_per_usd*s.diamonds_per_usd)::bigint;
  commission_diamonds:=round(commission_coins::numeric/s.coins_per_usd*s.diamonds_per_usd)::bigint;
  host_diamonds:=least(
    round(host_coins::numeric/s.coins_per_usd*s.diamonds_per_usd)::bigint,
    greatest(0,gross_diamonds-commission_diamonds)
  );
  platform_diamonds:=greatest(0,gross_diamonds-commission_diamonds-host_diamonds);

  insert into public.zoonl_earning_ledger(
    user_id,agency_id,event_type,source_transaction_id,source_date,
    gross_diamonds,agency_commission_diamonds,streamer_diamonds,
    platform_retained_diamonds,metadata,created_at
  ) values(
    new.receiver_id,a_id,'gift_earning',new.id,event_day,
    gross_diamonds,commission_diamonds,host_diamonds,platform_diamonds,
    jsonb_build_object(
      'gift_code',new.zoonl_gift_code,'gift_name',new.zoonl_gift_name,
      'coins_spent',new.coins_spent,
      'creator_remuneration_coins',gross_coins,
      'agency_commission_coins',commission_coins,
      'streamer_coins',host_coins,'platform_retained_coins',platform_coins,
      'coins_per_usd',s.coins_per_usd,'diamonds_per_usd',s.diamonds_per_usd,
      'gross_usd',gross_usd,'agency_commission_usd',commission_usd,
      'streamer_usd',host_usd,'platform_retained_usd',platform_usd,
      'agency_commission_percent',commission_pct,
      'direct_host_share_percent',70,
      'host_share_percent',70,
      'platform_share_percent',case when a_id is null then 30 else 20 end,
      'currency_units_corrected',true
    ),new.created_at
  ) on conflict do nothing returning id into ledger_id;

  if ledger_id is not null then
    insert into public.wallets(user_id) values(new.receiver_id) on conflict(user_id) do nothing;
    update public.wallets set diamonds=diamonds+host_diamonds,updated_at=now()
    where user_id=new.receiver_id;

    insert into public.wallet_transactions(
      user_id,transaction_type,currency,amount,reference_id,description,created_at
    ) values(
      new.receiver_id,'gift_earning','diamonds',host_diamonds,ledger_id,
      'ZOONL LIVE gift earning • '||gross_coins::text||
        ' creator Coins • Host 70% net '||host_usd::text||' USD',new.created_at
    );

    insert into public.streamer_earnings(
      streamer_id,agency_id,source_type,gross_amount,agency_commission,
      streamer_amount,currency,reference_id,created_at
    ) values(
      new.receiver_id,a_id,'gift',gross_diamonds,commission_diamonds,
      host_diamonds,'DIAMOND',ledger_id,new.created_at
    );
  end if;

  select coalesce(sum(t.coins_spent),0)::bigint into daily_coins
  from public.zoonl_live_gift_transactions t
  where t.project_name='ZOONL LIVE' and t.status='ZOONL_LIVE_COMPLETED'
    and t.receiver_id=new.receiver_id
    and t.created_at>=(event_day::timestamp at time zone 'UTC')
    and t.created_at<((event_day+1)::timestamp at time zone 'UTC');

  if daily_coins>=coalesce(s.daily_sending_threshold_coins,2000000)
     and coalesce(s.daily_sending_bonus_diamonds,0)>0 then
    insert into public.zoonl_earning_ledger(
      user_id,agency_id,event_type,source_date,gross_diamonds,
      agency_commission_diamonds,streamer_diamonds,platform_retained_diamonds,metadata
    ) values(
      new.receiver_id,a_id,'daily_sending_bonus',event_day,
      s.daily_sending_bonus_diamonds,0,s.daily_sending_bonus_diamonds,0,
      jsonb_build_object('daily_sending_coins',daily_coins,
        'threshold_coins',s.daily_sending_threshold_coins)
    ) on conflict do nothing returning id into bonus_id;

    if bonus_id is not null then
      update public.wallets set diamonds=diamonds+s.daily_sending_bonus_diamonds,updated_at=now()
      where user_id=new.receiver_id;
      insert into public.wallet_transactions(
        user_id,transaction_type,currency,amount,reference_id,description
      ) values(
        new.receiver_id,'daily_sending_bonus','diamonds',
        s.daily_sending_bonus_diamonds,bonus_id,'ZOONL LIVE daily sending bonus'
      );
      insert into public.streamer_earnings(
        streamer_id,agency_id,source_type,gross_amount,agency_commission,
        streamer_amount,currency,reference_id
      ) values(
        new.receiver_id,a_id,'bonus',s.daily_sending_bonus_diamonds,0,
        s.daily_sending_bonus_diamonds,'DIAMOND',bonus_id
      );
      insert into public.user_notifications(
        user_id,title,body,notification_type,related_id,is_read
      ) values(
        new.receiver_id,'Daily Sending Bonus Awarded',
        'You reached the daily sending target and received '||
          s.daily_sending_bonus_diamonds::text||' Diamonds.',
        'earning_bonus',bonus_id,false
      );
    end if;
  end if;
  return new;
end;
$function$


CREATE OR REPLACE FUNCTION public.credit_zoonl_platform_share_to_wallet(p_ledger_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare
  v_ledger public.zoonl_earning_ledger%rowtype;
  v_owner_id uuid;
  v_usd numeric(18,2);
  v_coins bigint;
  v_gross bigint;
  v_inserted uuid;
  v_balance numeric(18,2);
begin
  select * into v_ledger from public.zoonl_earning_ledger where id=p_ledger_id;
  if not found or not (v_ledger.metadata ? 'platform_retained_usd') then return; end if;
  v_usd:=round(coalesce((v_ledger.metadata->>'platform_retained_usd')::numeric,0),2);
  v_coins:=coalesce((v_ledger.metadata->>'platform_retained_coins')::numeric,0)::bigint;
  v_gross:=coalesce((v_ledger.metadata->>'creator_remuneration_coins')::numeric,0)::bigint;
  if v_usd<=0 then return; end if;

  select user_id into v_owner_id
  from public.user_public_profiles where zoonl_id::text='10001'
  limit 1;
  if v_owner_id is null then raise exception 'ZOONL_OWNER_ACCOUNT_NOT_FOUND'; end if;

  insert into public.zoonl_platform_earning_credits(
    ledger_id,owner_user_id,gross_coins,platform_coins,platform_usd
  ) values(p_ledger_id,v_owner_id,v_gross,v_coins,v_usd)
  on conflict(ledger_id) do nothing returning ledger_id into v_inserted;
  if v_inserted is null then return; end if;

  insert into public.zoonl_currency_wallets(user_id,currency_code,balance)
  values(v_owner_id,'USD',v_usd)
  on conflict(user_id,currency_code) do update
    set balance=public.zoonl_currency_wallets.balance+excluded.balance,updated_at=now();

  select balance into v_balance from public.zoonl_currency_wallets
  where user_id=v_owner_id and currency_code='USD';

  insert into public.zoonl_currency_wallet_transactions(
    user_id,currency_code,transaction_type,amount,balance_after,reference_id,description
  ) values(
    v_owner_id,'USD','platform_earning_credit',v_usd,v_balance,p_ledger_id,
    'ZOONL LIVE platform share • '||v_coins::text||' Coins from '||v_gross::text||' gross Coins'
  );
end;
$function$


CREATE OR REPLACE FUNCTION public.credit_zoonl_platform_share_wallet_trigger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
begin
  perform public.credit_zoonl_platform_share_to_wallet(new.id);
  return new;
end;
$function$


CREATE OR REPLACE FUNCTION public.get_my_cashout_dashboard()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare
  uid uuid:=auth.uid();
  dash jsonb;
  w bigint:=0;
  rates jsonb;
  wallets_json jsonb;
  conversions jsonb;
  withdrawals jsonb;
  currency_transactions jsonb;
  agency jsonb;
  has_password boolean:=false;
  reset_at timestamptz;
  host_ok boolean:=false;
  adult_verified boolean:=false;
  agency_owner_ok boolean:=false;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  dash:=public.get_my_earning_dashboard(date_trunc('month',now())::date);
  select coalesce(diamonds,0) into w from public.wallets where user_id=uid;
  w:=coalesce(w,0);
  select exists(select 1 from public.zoonl_cashout_credentials where user_id=uid),
    (select reset_requested_at from public.zoonl_cashout_credentials where user_id=uid)
    into has_password,reset_at;
  select exists(select 1 from public.host_applications a where a.user_id=uid and a.application_status='approved') into host_ok;
  select exists(select 1 from public.host_verification_submissions h
    where h.user_id=uid and h.verification_status='approved'
      and h.date_of_birth<=(current_date-interval '18 years')::date) into adult_verified;
  select exists(select 1 from public.agencies a where a.owner_id=uid and a.agency_status='approved'
    and a.agency_type in ('streamer','both')) into agency_owner_ok;

  select coalesce(jsonb_agg(jsonb_build_object(
    'currency_code',currency_code,'usd_per_unit',usd_per_unit) order by currency_code),'[]'::jsonb)
  into rates from public.zoonl_payout_currency_rates where enabled=true;
  select coalesce(jsonb_agg(jsonb_build_object(
    'currency_code',currency_code,'balance',balance) order by currency_code),'[]'::jsonb)
  into wallets_json from public.zoonl_currency_wallets where user_id=uid;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',id,'diamonds_spent',diamonds_spent,'usd_equivalent',usd_equivalent,
    'currency_code',currency_code,'currency_amount',currency_amount,'created_at',created_at)
    order by created_at desc),'[]'::jsonb)
  into conversions from (select * from public.zoonl_cashout_conversions
    where user_id=uid order by created_at desc limit 20) c;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',id,'amount',amount,'fee_percent',fee_percent,'fee_amount',fee_amount,
    'net_amount',net_amount,'currency',currency,'payout_method',payout_method,
    'request_status',request_status,'admin_note',admin_note,'provider_reference',provider_reference,
    'created_at',created_at,'paid_at',paid_at,'processing_due_at',processing_due_at)
    order by created_at desc),'[]'::jsonb)
  into withdrawals from (select * from public.withdrawal_requests
    where user_id=uid order by created_at desc limit 20) wr;
  select coalesce(jsonb_agg(jsonb_build_object(
    'currency_code',ct.currency_code,'transaction_type',ct.transaction_type,
    'amount',ct.amount,'balance_after',ct.balance_after,'description',ct.description,
    'created_at',ct.created_at) order by ct.created_at desc),'[]'::jsonb)
  into currency_transactions
  from (select * from public.zoonl_currency_wallet_transactions
    where user_id=uid order by created_at desc limit 50) ct;
  select jsonb_build_object('agency_id',a.id,'agency_name',a.agency_name,
    'agency_code',a.agency_code,'commission_percent',10)
  into agency
  from public.agencies a
  left join public.agency_members am on am.agency_id=a.id
    and am.user_id=uid and am.member_status='active'
  where a.agency_status='approved' and (a.owner_id=uid or am.user_id=uid)
  order by case when a.owner_id=uid then 0 else 1 end,
    coalesce(am.joined_at,a.created_at) desc limit 1;

  return jsonb_build_object(
    'has_password',has_password,'password_reset_requested_at',reset_at,
    'adult_host_approved',host_ok,
    'cashout_eligible',adult_verified and (host_ok or agency_owner_ok),
    'host_conversion_allowed',adult_verified and host_ok,
    'agency_owner_cashout_allowed',adult_verified and agency_owner_ok,
    'diamonds_balance',w,'cashout_minimum_usd',dash->'cashout_minimum_usd',
    'minimum_cashout_diamonds',dash->'minimum_cashout_diamonds',
    'diamonds_per_usd',dash->'diamonds_per_usd',
    'rules_enforced',dash->'rules_enforced','valid_days',dash->'valid_days',
    'valid_days_required',dash->'valid_days_required',
    'grace_period_active',dash->'grace_period_active',
    'currency_rates',rates,'currency_wallets',wallets_json,
    'conversions',conversions,'withdrawal_history',withdrawals,
    'currency_transactions',currency_transactions,'agency',agency
  );
end;
$function$


CREATE OR REPLACE FUNCTION public.owner_review_zoonl_withdrawal(p_request_id uuid, p_decision text, p_note text DEFAULT NULL::text, p_provider_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare
  uid uuid:=auth.uid();
  req public.withdrawal_requests%rowtype;
  decision text:=lower(trim(coalesce(p_decision,'')));
  v_balance_after numeric(18,2);
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  if decision not in ('under_review','approved','rejected','paid') then raise exception 'INVALID_DECISION'; end if;
  select * into req from public.withdrawal_requests where id=p_request_id for update;
  if not found then raise exception 'WITHDRAWAL_NOT_FOUND'; end if;
  if decision='paid' and req.request_status<>'approved' then raise exception 'APPROVE_BEFORE_MARKING_PAID'; end if;
  if decision='rejected' then
    if req.request_status not in ('pending','under_review','approved') then raise exception 'WITHDRAWAL_ALREADY_FINAL'; end if;
    insert into public.zoonl_currency_wallets(user_id,currency_code,balance)
    values(req.user_id,req.currency,req.amount)
    on conflict(user_id,currency_code) do update
      set balance=public.zoonl_currency_wallets.balance+excluded.balance,updated_at=now();
    select cw.balance into v_balance_after from public.zoonl_currency_wallets cw
    where cw.user_id=req.user_id and cw.currency_code=req.currency;
    insert into public.zoonl_currency_wallet_transactions(
      user_id,currency_code,transaction_type,amount,balance_after,reference_id,description
    ) values(
      req.user_id,req.currency,'withdrawal_refund',req.amount,v_balance_after,req.id,
      'Rejected withdrawal refunded in full, including reserved fee amount'
    );
  elsif decision='approved' and req.request_status not in ('pending','under_review') then
    raise exception 'WITHDRAWAL_NOT_PENDING';
  elsif decision='under_review' and req.request_status<>'pending' then
    raise exception 'WITHDRAWAL_NOT_PENDING';
  elsif decision='paid' and req.request_status<>'approved' then
    raise exception 'WITHDRAWAL_NOT_APPROVED';
  end if;

  update public.withdrawal_requests set request_status=decision,
    admin_note=coalesce(nullif(trim(p_note),''),admin_note),
    reviewed_by=uid,reviewed_at=now(),
    provider_reference=coalesce(nullif(trim(p_provider_reference),''),provider_reference),
    paid_at=case when decision='paid' then now() else paid_at end
  where id=p_request_id;

  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(req.user_id,
    case when decision='paid' then 'Withdrawal Marked Paid'
         when decision='approved' then 'Withdrawal Approved'
         when decision='rejected' then 'Withdrawal Rejected'
         else 'Withdrawal Under Review' end,
    case when decision='paid' then 'Your payout was marked paid. Gross: '||req.amount::text||' '||req.currency||
      '; 1% fee: '||coalesce(req.fee_amount,0)::text||' '||req.currency||
      '; net payout: '||coalesce(nullif(req.net_amount,0),req.amount)::text||' '||req.currency||
      '. Check the payout reference in your history.'
      when decision='approved' then 'Your withdrawal was approved and is awaiting payout processing.'
      when decision='rejected' then 'Your withdrawal was rejected and the full reserved amount was returned to your currency wallet.'
      else 'Your withdrawal is under review.' end,
    'withdrawal_update',p_request_id,false);

  insert into public.admin_audit_logs(admin_id,action_type,target_table,target_id,action_details)
  values(uid,'withdrawal_'||decision,'withdrawal_requests',p_request_id,
    jsonb_build_object('user_id',req.user_id,'gross_amount',req.amount,
      'fee_percent',coalesce(req.fee_percent,0),'fee_amount',coalesce(req.fee_amount,0),
      'net_amount',coalesce(nullif(req.net_amount,0),req.amount),
      'currency',req.currency,'provider_reference',p_provider_reference,'note',p_note));

  return jsonb_build_object('success',true,'request_id',p_request_id,
    'request_status',decision,'gross_amount',req.amount,
    'fee_percent',coalesce(req.fee_percent,0),'fee_amount',coalesce(req.fee_amount,0),
    'net_amount',coalesce(nullif(req.net_amount,0),req.amount),'currency',req.currency);
end;
$function$


CREATE OR REPLACE FUNCTION public.request_zoonl_withdrawal(p_currency_code text, p_amount numeric, p_payout_method text, p_payout_details jsonb, p_password text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth', 'extensions'
AS $function$
declare
  uid uuid:=auth.uid();
  c public.zoonl_cashout_credentials%rowtype;
  rate numeric(16,8);
  v_balance numeric(18,2);
  usd numeric(18,2);
  v_balance_after numeric(18,2);
  req_id uuid;
  agency_id uuid;
  attempts integer;
  fee numeric(18,2);
  net numeric(18,2);
  adult_verified boolean:=false;
  approved_host boolean:=false;
  approved_agency_owner boolean:=false;
  code text:=upper(trim(coalesce(p_currency_code,'')));
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_amount is null or p_amount<=0 or round(p_amount,2)<>p_amount
    or length(trim(coalesce(p_payout_method,'')))=0
    or p_payout_details is null or jsonb_typeof(p_payout_details)<>'object'
    or p_payout_details='{}'::jsonb or pg_column_size(p_payout_details)>8192 then
    return jsonb_build_object('success',false,'code','INVALID_WITHDRAWAL_DETAILS');
  end if;
  select * into c from public.zoonl_cashout_credentials where user_id=uid for update;
  if not found then return jsonb_build_object('success',false,'code','PASSWORD_NOT_SET'); end if;
  if c.locked_until is not null and c.locked_until>now() then
    return jsonb_build_object('success',false,'code','PASSWORD_LOCKED','locked_until',c.locked_until);
  end if;
  if extensions.crypt(coalesce(p_password,''),c.password_hash)<>c.password_hash then
    attempts:=c.failed_attempts+1;
    update public.zoonl_cashout_credentials set failed_attempts=attempts,
      locked_until=case when attempts>=5 then now()+interval '15 minutes' else null end
    where user_id=uid;
    return jsonb_build_object('success',false,'code','INVALID_PASSWORD','remaining_attempts',greatest(0,5-attempts));
  end if;
  update public.zoonl_cashout_credentials set failed_attempts=0,locked_until=null where user_id=uid;

  select exists(select 1 from public.host_verification_submissions h
    where h.user_id=uid and h.verification_status='approved'
      and h.date_of_birth<=(current_date-interval '18 years')::date) into adult_verified;
  select exists(select 1 from public.host_applications
    where user_id=uid and application_status='approved') into approved_host;
  select exists(select 1 from public.agencies
    where owner_id=uid and agency_status='approved' and agency_type in ('streamer','both'))
    into approved_agency_owner;
  if not adult_verified or not (approved_host or approved_agency_owner) then
    return jsonb_build_object('success',false,'code','APPROVED_ADULT_HOST_REQUIRED');
  end if;

  select usd_per_unit into rate from public.zoonl_payout_currency_rates
  where currency_code=code and enabled=true;
  if rate is null then return jsonb_build_object('success',false,'code','CURRENCY_NOT_ENABLED'); end if;
  select cw.balance into v_balance from public.zoonl_currency_wallets cw
  where cw.user_id=uid and cw.currency_code=code for update;
  if coalesce(v_balance,0)<p_amount then
    return jsonb_build_object('success',false,'code','INSUFFICIENT_CURRENCY_WALLET',
      'available_balance',coalesce(v_balance,0));
  end if;

  usd:=round(p_amount*rate,2);
  if usd<(select cashout_minimum_usd from public.zoonl_earning_settings where id=1) then
    return jsonb_build_object('success',false,'code','MINIMUM_CASHOUT_NOT_MET',
      'minimum_usd',(select cashout_minimum_usd from public.zoonl_earning_settings where id=1));
  end if;

  fee:=round(p_amount*0.01,2);
  net:=round(p_amount-fee,2);
  select a.id into agency_id from public.agencies a
  where a.owner_id=uid and a.agency_status='approved' and a.agency_type in ('streamer','both')
  order by a.created_at desc limit 1;
  if agency_id is null then
    select a.id into agency_id from public.agency_members am
    join public.agencies a on a.id=am.agency_id
    where am.user_id=uid and am.member_status='active' and a.agency_status='approved'
    order by am.joined_at desc limit 1;
  end if;

  update public.zoonl_currency_wallets set balance=balance-p_amount,updated_at=now()
  where user_id=uid and currency_code=code;
  insert into public.withdrawal_requests(
    user_id,amount,currency,payout_method,payout_details,request_status,agency_id,
    usd_equivalent,currency_rate,requested_diamonds,fee_percent,fee_amount,net_amount
  ) values(
    uid,p_amount,code,trim(p_payout_method),p_payout_details,'pending',agency_id,
    usd,rate,ceil(usd*(select diamonds_per_usd from public.zoonl_earning_settings where id=1))::bigint,
    1.00,fee,net
  ) returning id into req_id;

  select balance into v_balance_after from public.zoonl_currency_wallets
  where user_id=uid and currency_code=code;
  insert into public.zoonl_currency_wallet_transactions(
    user_id,currency_code,transaction_type,amount,balance_after,reference_id,description
  ) values(
    uid,code,'withdrawal_debit',-p_amount,v_balance_after,req_id,
    'Withdrawal reserved: gross '||p_amount::text||', 1% fee '||fee::text||', net payout '||net::text
  );
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(uid,'Withdrawal Request Submitted',
    'Your request is submitted. Gross: '||p_amount::text||' '||code||
    '; 1% fee: '||fee::text||' '||code||'; expected net payout: '||net::text||
    ' '||code||'. Processing target: within 24 hours.',
    'withdrawal_request',req_id,false);
  return jsonb_build_object(
    'success',true,'request_id',req_id,'amount',p_amount,'fee_percent',1,
    'fee_amount',fee,'net_amount',net,'currency',code,'usd_equivalent',usd,
    'request_status','pending','processing_due_at',now()+interval '24 hours'
  );
end;
$function$


drop trigger if exists trg_credit_zoonl_platform_share_wallet on public.zoonl_earning_ledger;
create trigger trg_credit_zoonl_platform_share_wallet after insert on public.zoonl_earning_ledger
for each row execute function public.credit_zoonl_platform_share_wallet_trigger();
revoke all on function public.credit_zoonl_platform_share_to_wallet(uuid) from public,anon,authenticated;
revoke all on function public.credit_zoonl_platform_share_wallet_trigger() from public,anon,authenticated;
