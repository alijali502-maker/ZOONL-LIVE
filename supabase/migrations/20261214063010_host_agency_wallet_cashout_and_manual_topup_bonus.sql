alter table public.manual_topup_requests
  add column if not exists base_coins bigint,
  add column if not exists bonus_percent numeric(5,2) not null default 0,
  add column if not exists bonus_coins bigint not null default 0;
update public.manual_topup_requests
set base_coins=coalesce(base_coins,coins), bonus_percent=coalesce(bonus_percent,0), bonus_coins=coalesce(bonus_coins,0)
where base_coins is null;
alter table public.manual_topup_requests alter column base_coins set not null;

alter table public.withdrawal_requests add column if not exists processing_due_at timestamptz;
update public.withdrawal_requests set processing_due_at=created_at+interval '24 hours' where processing_due_at is null;
alter table public.withdrawal_requests alter column processing_due_at set default (now()+interval '24 hours'), alter column processing_due_at set not null;

alter table public.zoonl_currency_wallet_transactions
  drop constraint if exists zoonl_currency_wallet_transactions_transaction_type_check;
alter table public.zoonl_currency_wallet_transactions
  add constraint zoonl_currency_wallet_transactions_transaction_type_check
  check (transaction_type = any(array['cashout_conversion_credit','withdrawal_debit','withdrawal_refund','basic_salary_credit','agency_commission_credit']::text[]));

create table if not exists public.zoonl_agency_commission_wallet_credits (
  ledger_id uuid primary key references public.zoonl_earning_ledger(id) on delete restrict,
  agency_id uuid not null references public.agencies(id) on delete restrict,
  owner_id uuid not null references auth.users(id) on delete restrict,
  commission_diamonds bigint not null check(commission_diamonds>0),
  diamonds_per_usd numeric(18,4) not null check(diamonds_per_usd>0),
  usd_amount numeric(18,2) not null check(usd_amount>0),
  created_at timestamptz not null default now()
);
alter table public.zoonl_agency_commission_wallet_credits enable row level security;
revoke all on public.zoonl_agency_commission_wallet_credits from anon,authenticated;

create or replace function public.credit_zoonl_agency_commission_to_wallet(p_ledger_id uuid)
returns void language plpgsql security definer
set search_path to 'pg_catalog','public','auth'
as $function$
declare
  v_ledger public.zoonl_earning_ledger%rowtype;
  v_owner_id uuid;
  v_rate numeric(18,4);
  v_usd numeric(18,2);
  v_inserted uuid;
  v_balance numeric(18,2);
begin
  select * into v_ledger from public.zoonl_earning_ledger where id=p_ledger_id;
  if not found or v_ledger.agency_id is null or coalesce(v_ledger.agency_commission_diamonds,0)<=0 then return; end if;
  select owner_id into v_owner_id from public.agencies
  where id=v_ledger.agency_id and agency_status='approved' and agency_type in ('streamer','both');
  if v_owner_id is null then return; end if;
  select diamonds_per_usd into v_rate from public.zoonl_earning_settings where id=1;
  if v_rate is null or v_rate<=0 then raise exception 'DIAMOND_USD_RATE_UNAVAILABLE'; end if;
  v_usd:=round(v_ledger.agency_commission_diamonds/v_rate,2);
  if v_usd<=0 then return; end if;

  insert into public.zoonl_agency_commission_wallet_credits(ledger_id,agency_id,owner_id,commission_diamonds,diamonds_per_usd,usd_amount)
  values(p_ledger_id,v_ledger.agency_id,v_owner_id,v_ledger.agency_commission_diamonds,v_rate,v_usd)
  on conflict(ledger_id) do nothing returning ledger_id into v_inserted;
  if v_inserted is null then return; end if;

  insert into public.zoonl_currency_wallets(user_id,currency_code,balance)
  values(v_owner_id,'USD',v_usd)
  on conflict(user_id,currency_code) do update
    set balance=public.zoonl_currency_wallets.balance+excluded.balance,updated_at=now();
  select balance into v_balance from public.zoonl_currency_wallets where user_id=v_owner_id and currency_code='USD';
  insert into public.zoonl_currency_wallet_transactions(user_id,currency_code,transaction_type,amount,balance_after,reference_id,description)
  values(v_owner_id,'USD','agency_commission_credit',v_usd,v_balance,p_ledger_id,
    'ZOONL LIVE approved host agency commission • '||v_ledger.agency_commission_diamonds::text||
    ' Diamonds at '||v_rate::text||' Diamonds per USD');
end;
$function$;
revoke all on function public.credit_zoonl_agency_commission_to_wallet(uuid) from public,anon,authenticated;

create or replace function public.credit_zoonl_agency_commission_wallet_trigger()
returns trigger language plpgsql security definer set search_path to 'pg_catalog','public'
as $function$
begin
  perform public.credit_zoonl_agency_commission_to_wallet(new.id);
  return new;
end;
$function$;
revoke all on function public.credit_zoonl_agency_commission_wallet_trigger() from public,anon,authenticated;
drop trigger if exists trg_credit_zoonl_agency_commission_wallet on public.zoonl_earning_ledger;
create trigger trg_credit_zoonl_agency_commission_wallet after insert on public.zoonl_earning_ledger
for each row execute function public.credit_zoonl_agency_commission_wallet_trigger();

do $backfill$
declare r record;
begin
  for r in select l.id from public.zoonl_earning_ledger l join public.agencies a on a.id=l.agency_id
    where l.agency_commission_diamonds>0 and a.agency_status='approved' and a.agency_type in ('streamer','both')
    order by l.created_at,l.id
  loop perform public.credit_zoonl_agency_commission_to_wallet(r.id); end loop;
end;
$backfill$;

create or replace function public.set_zoonl_cashout_password(p_password text)
returns jsonb language plpgsql security definer
set search_path to 'pg_catalog','public','auth','extensions'
as $function$
declare
  uid uuid:=auth.uid(); inserted_uid uuid;
  adult_verified boolean:=false; approved_host boolean:=false; approved_agency_owner boolean:=false;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if length(coalesce(p_password,''))<8 or length(p_password)>64 then return jsonb_build_object('success',false,'code','PASSWORD_LENGTH'); end if;
  select exists(select 1 from public.host_verification_submissions h where h.user_id=uid and h.verification_status='approved'
    and h.date_of_birth<=(current_date-interval '18 years')::date) into adult_verified;
  select exists(select 1 from public.host_applications where user_id=uid and application_status='approved') into approved_host;
  select exists(select 1 from public.agencies where owner_id=uid and agency_status='approved' and agency_type in ('streamer','both')) into approved_agency_owner;
  if not adult_verified or not (approved_host or approved_agency_owner) then
    return jsonb_build_object('success',false,'code','APPROVED_ADULT_HOST_REQUIRED');
  end if;
  insert into public.zoonl_cashout_credentials(user_id,password_hash)
  values(uid,extensions.crypt(p_password,extensions.gen_salt('bf',12)))
  on conflict(user_id) do nothing returning user_id into inserted_uid;
  if inserted_uid is null then return jsonb_build_object('success',false,'code','PASSWORD_ALREADY_SET'); end if;
  return jsonb_build_object('success',true);
end;
$function$;

create or replace function public.request_zoonl_withdrawal(
  p_currency_code text,p_amount numeric,p_payout_method text,p_payout_details jsonb,p_password text
)
returns jsonb language plpgsql security definer
set search_path to 'pg_catalog','public','auth','extensions'
as $function$
declare
  uid uuid:=auth.uid(); c public.zoonl_cashout_credentials%rowtype;
  rate numeric(16,8); v_balance numeric(18,2); usd numeric(18,2); v_balance_after numeric(18,2);
  req_id uuid; agency_id uuid; attempts integer;
  adult_verified boolean:=false; approved_host boolean:=false; approved_agency_owner boolean:=false;
  code text:=upper(trim(coalesce(p_currency_code,'')));
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_amount is null or p_amount<=0 or round(p_amount,2)<>p_amount or length(trim(coalesce(p_payout_method,'')))=0
    or p_payout_details is null or jsonb_typeof(p_payout_details)<>'object' or p_payout_details='{}'::jsonb
    or pg_column_size(p_payout_details)>8192 then
    return jsonb_build_object('success',false,'code','INVALID_WITHDRAWAL_DETAILS');
  end if;
  select * into c from public.zoonl_cashout_credentials where user_id=uid for update;
  if not found then return jsonb_build_object('success',false,'code','PASSWORD_NOT_SET'); end if;
  if c.locked_until is not null and c.locked_until>now() then return jsonb_build_object('success',false,'code','PASSWORD_LOCKED','locked_until',c.locked_until); end if;
  if extensions.crypt(coalesce(p_password,''),c.password_hash)<>c.password_hash then
    attempts:=c.failed_attempts+1;
    update public.zoonl_cashout_credentials set failed_attempts=attempts,
      locked_until=case when attempts>=5 then now()+interval '15 minutes' else null end where user_id=uid;
    return jsonb_build_object('success',false,'code','INVALID_PASSWORD','remaining_attempts',greatest(0,5-attempts));
  end if;
  update public.zoonl_cashout_credentials set failed_attempts=0,locked_until=null where user_id=uid;

  select exists(select 1 from public.host_verification_submissions h where h.user_id=uid and h.verification_status='approved'
    and h.date_of_birth<=(current_date-interval '18 years')::date) into adult_verified;
  select exists(select 1 from public.host_applications where user_id=uid and application_status='approved') into approved_host;
  select exists(select 1 from public.agencies where owner_id=uid and agency_status='approved' and agency_type in ('streamer','both')) into approved_agency_owner;
  if not adult_verified or not (approved_host or approved_agency_owner) then
    return jsonb_build_object('success',false,'code','APPROVED_ADULT_HOST_REQUIRED');
  end if;

  select usd_per_unit into rate from public.zoonl_payout_currency_rates where currency_code=code and enabled=true;
  if rate is null then return jsonb_build_object('success',false,'code','CURRENCY_NOT_ENABLED'); end if;
  select cw.balance into v_balance from public.zoonl_currency_wallets cw
  where cw.user_id=uid and cw.currency_code=code for update;
  if coalesce(v_balance,0)<p_amount then
    return jsonb_build_object('success',false,'code','INSUFFICIENT_CURRENCY_WALLET','available_balance',coalesce(v_balance,0));
  end if;
  usd:=round(p_amount*rate,2);
  if usd<(select cashout_minimum_usd from public.zoonl_earning_settings where id=1) then
    return jsonb_build_object('success',false,'code','MINIMUM_CASHOUT_NOT_MET',
      'minimum_usd',(select cashout_minimum_usd from public.zoonl_earning_settings where id=1));
  end if;

  select a.id into agency_id from public.agencies a
  where a.owner_id=uid and a.agency_status='approved' and a.agency_type in ('streamer','both')
  order by a.created_at desc limit 1;
  if agency_id is null then
    select a.id into agency_id from public.agency_members am join public.agencies a on a.id=am.agency_id
    where am.user_id=uid and am.member_status='active' and a.agency_status='approved'
    order by am.joined_at desc limit 1;
  end if;

  update public.zoonl_currency_wallets set balance=balance-p_amount,updated_at=now()
  where user_id=uid and currency_code=code;
  insert into public.withdrawal_requests(user_id,amount,currency,payout_method,payout_details,request_status,agency_id,usd_equivalent,currency_rate,requested_diamonds)
  values(uid,p_amount,code,trim(p_payout_method),p_payout_details,'pending',agency_id,usd,rate,
    ceil(usd*(select diamonds_per_usd from public.zoonl_earning_settings where id=1))::bigint)
  returning id into req_id;

  select balance into v_balance_after from public.zoonl_currency_wallets where user_id=uid and currency_code=code;
  insert into public.zoonl_currency_wallet_transactions(user_id,currency_code,transaction_type,amount,balance_after,reference_id,description)
  values(uid,code,'withdrawal_debit',-p_amount,v_balance_after,req_id,'Currency wallet withdrawal request reserved');
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(uid,'Withdrawal Request Submitted',
    'Your withdrawal request is submitted. Processing target: within 24 hours. The amount is reserved until the Owner completes review.',
    'withdrawal_request',req_id,false);
  return jsonb_build_object('success',true,'request_id',req_id,'amount',p_amount,'currency',code,
    'usd_equivalent',usd,'request_status','pending','processing_due_at',now()+interval '24 hours');
end;
$function$;

create or replace function public.get_my_cashout_dashboard()
returns jsonb language plpgsql security definer
set search_path to 'pg_catalog','public','auth'
as $function$
declare
  uid uuid:=auth.uid(); dash jsonb; w bigint:=0;
  rates jsonb; wallets_json jsonb; conversions jsonb; withdrawals jsonb; currency_transactions jsonb; agency jsonb;
  has_password boolean:=false; reset_at timestamptz;
  host_ok boolean:=false; adult_verified boolean:=false; agency_owner_ok boolean:=false;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  dash:=public.get_my_earning_dashboard(date_trunc('month',now())::date);
  select coalesce(diamonds,0) into w from public.wallets where user_id=uid;
  w:=coalesce(w,0);
  select exists(select 1 from public.zoonl_cashout_credentials where user_id=uid),
    (select reset_requested_at from public.zoonl_cashout_credentials where user_id=uid)
    into has_password,reset_at;
  select exists(select 1 from public.host_applications a where a.user_id=uid and a.application_status='approved') into host_ok;
  select exists(select 1 from public.host_verification_submissions h where h.user_id=uid and h.verification_status='approved'
    and h.date_of_birth<=(current_date-interval '18 years')::date) into adult_verified;
  select exists(select 1 from public.agencies a where a.owner_id=uid and a.agency_status='approved'
    and a.agency_type in ('streamer','both')) into agency_owner_ok;

  select coalesce(jsonb_agg(jsonb_build_object('currency_code',currency_code,'usd_per_unit',usd_per_unit) order by currency_code),'[]'::jsonb)
    into rates from public.zoonl_payout_currency_rates where enabled=true;
  select coalesce(jsonb_agg(jsonb_build_object('currency_code',currency_code,'balance',balance) order by currency_code),'[]'::jsonb)
    into wallets_json from public.zoonl_currency_wallets where user_id=uid;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'diamonds_spent',diamonds_spent,'usd_equivalent',usd_equivalent,
    'currency_code',currency_code,'currency_amount',currency_amount,'created_at',created_at) order by created_at desc),'[]'::jsonb)
    into conversions from (select * from public.zoonl_cashout_conversions where user_id=uid order by created_at desc limit 20) c;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'amount',amount,'currency',currency,'payout_method',payout_method,
    'request_status',request_status,'admin_note',admin_note,'provider_reference',provider_reference,
    'created_at',created_at,'paid_at',paid_at,'processing_due_at',processing_due_at) order by created_at desc),'[]'::jsonb)
    into withdrawals from (select * from public.withdrawal_requests where user_id=uid order by created_at desc limit 20) wr;
  select coalesce(jsonb_agg(jsonb_build_object('currency_code',ct.currency_code,'transaction_type',ct.transaction_type,
    'amount',ct.amount,'balance_after',ct.balance_after,'description',ct.description,'created_at',ct.created_at)
    order by ct.created_at desc),'[]'::jsonb)
    into currency_transactions
  from (select * from public.zoonl_currency_wallet_transactions where user_id=uid order by created_at desc limit 50) ct;
  select jsonb_build_object('agency_id',a.id,'agency_name',a.agency_name,'agency_code',a.agency_code,'commission_percent',a.commission_percent)
    into agency from public.agencies a left join public.agency_members am
    on am.agency_id=a.id and am.user_id=uid and am.member_status='active'
    where a.agency_status='approved' and (a.owner_id=uid or am.user_id=uid)
    order by case when a.owner_id=uid then 0 else 1 end, coalesce(am.joined_at,a.created_at) desc limit 1;

  return jsonb_build_object(
    'has_password',has_password,'password_reset_requested_at',reset_at,
    'adult_host_approved',host_ok,
    'cashout_eligible',adult_verified and (host_ok or agency_owner_ok),
    'host_conversion_allowed',adult_verified and host_ok,
    'agency_owner_cashout_allowed',adult_verified and agency_owner_ok,
    'diamonds_balance',w,'cashout_minimum_usd',dash->'cashout_minimum_usd',
    'minimum_cashout_diamonds',dash->'minimum_cashout_diamonds','diamonds_per_usd',dash->'diamonds_per_usd',
    'rules_enforced',dash->'rules_enforced','valid_days',dash->'valid_days',
    'valid_days_required',dash->'valid_days_required','grace_period_active',dash->'grace_period_active',
    'currency_rates',rates,'currency_wallets',wallets_json,'conversions',conversions,
    'withdrawal_history',withdrawals,'currency_transactions',currency_transactions,'agency',agency
  );
end;
$function$;
