
create table if not exists public.zoonl_cashout_credentials (
 user_id uuid primary key references auth.users(id) on delete cascade,
 password_hash text not null,failed_attempts integer not null default 0,
 locked_until timestamptz,reset_requested_at timestamptz,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table if not exists public.zoonl_payout_currency_rates (
 currency_code text primary key check(currency_code=upper(currency_code) and length(currency_code)=3),
 usd_per_unit numeric(16,8) not null check(usd_per_unit>0),
 enabled boolean not null default true,updated_by uuid,updated_at timestamptz not null default now()
);
insert into public.zoonl_payout_currency_rates(currency_code,usd_per_unit,enabled) values('USD',1,true)
on conflict(currency_code) do nothing;
create table if not exists public.zoonl_currency_wallets (
 user_id uuid not null references auth.users(id) on delete cascade,
 currency_code text not null references public.zoonl_payout_currency_rates(currency_code),
 balance numeric(18,2) not null default 0 check(balance>=0),
 updated_at timestamptz not null default now(),primary key(user_id,currency_code)
);
create table if not exists public.zoonl_cashout_conversions (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete restrict,
 agency_id uuid references public.agencies(id) on delete set null,
 diamonds_spent bigint not null check(diamonds_spent>0),
 usd_equivalent numeric(18,2) not null check(usd_equivalent>0),
 currency_code text not null references public.zoonl_payout_currency_rates(currency_code),
 currency_amount numeric(18,2) not null check(currency_amount>0),
 usd_per_unit numeric(16,8) not null check(usd_per_unit>0),
 earning_ledger_id uuid references public.zoonl_earning_ledger(id),
 created_at timestamptz not null default now()
);
alter table public.withdrawal_requests
 add column if not exists conversion_id uuid references public.zoonl_cashout_conversions(id),
 add column if not exists agency_id uuid references public.agencies(id),
 add column if not exists requested_diamonds bigint,
 add column if not exists usd_equivalent numeric(18,2),
 add column if not exists currency_rate numeric(16,8),
 add column if not exists reviewed_by uuid,
 add column if not exists paid_at timestamptz,
 add column if not exists provider_reference text;
alter table public.zoonl_cashout_credentials enable row level security;
alter table public.zoonl_payout_currency_rates enable row level security;
alter table public.zoonl_currency_wallets enable row level security;
alter table public.zoonl_cashout_conversions enable row level security;
revoke all on public.zoonl_cashout_credentials from anon,authenticated;
revoke all on public.zoonl_payout_currency_rates from anon,authenticated;
revoke all on public.zoonl_currency_wallets from anon,authenticated;
revoke all on public.zoonl_cashout_conversions from anon,authenticated;
revoke insert,update,delete on public.withdrawal_requests from anon,authenticated;
grant select on public.withdrawal_requests to authenticated;
drop policy if exists "Owner can read all withdrawal requests" on public.withdrawal_requests;
create policy "Owner can read all withdrawal requests" on public.withdrawal_requests
for select to authenticated using(public.is_zoonl_owner());
CREATE OR REPLACE FUNCTION public.get_zoonl_earning_settings()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
declare r public.zoonl_earning_settings%rowtype; rates jsonb;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  select * into r from public.zoonl_earning_settings where id=1;
  if not found then raise exception 'EARNING_SETTINGS_NOT_FOUND'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('currency_code',currency_code,'usd_per_unit',usd_per_unit,'enabled',enabled) order by currency_code),'[]'::jsonb)
    into rates from public.zoonl_payout_currency_rates;
  return jsonb_build_object(
    'earning_rules_enabled',r.earning_rules_enabled,'grace_period_months',r.grace_period_months,
    'valid_days_required',r.valid_days_required,'minimum_continuous_live_minutes',r.minimum_continuous_live_minutes,
    'daily_sending_threshold_coins',r.daily_sending_threshold_coins,'daily_sending_bonus_diamonds',r.daily_sending_bonus_diamonds,
    'direct_host_share_percent',r.direct_host_share_percent,'cashout_minimum_usd',r.cashout_minimum_usd,
    'diamonds_per_usd',r.diamonds_per_usd,'basic_salary_target_diamonds',r.basic_salary_target_diamonds,
    'basic_salary_amount',r.basic_salary_amount,'basic_salary_currency',r.basic_salary_currency,
    'payout_currency_rates',rates,'updated_at',r.updated_at
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.owner_upsert_zoonl_payout_currency_rate(p_currency_code text, p_usd_per_unit numeric, p_enabled boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
declare code text:=upper(trim(coalesce(p_currency_code,'')));
begin
 if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 if not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 if length(code)<>3 or code !~ '^[A-Z]{3}$' or p_usd_per_unit is null or p_usd_per_unit<=0 then
   raise exception 'INVALID_CURRENCY_RATE';
 end if;
 if coalesce(p_enabled,false)=false and (
   exists(select 1 from public.zoonl_currency_wallets where currency_code=code and balance>0)
   or exists(select 1 from public.withdrawal_requests where currency=code and request_status in ('pending','under_review','approved'))
 ) then raise exception 'CURRENCY_HAS_OUTSTANDING_BALANCES_OR_REQUESTS'; end if;
 insert into public.zoonl_payout_currency_rates(currency_code,usd_per_unit,enabled,updated_by,updated_at)
 values(code,p_usd_per_unit,coalesce(p_enabled,true),auth.uid(),now())
 on conflict(currency_code) do update set usd_per_unit=excluded.usd_per_unit,
   enabled=excluded.enabled,updated_by=auth.uid(),updated_at=now();
 return jsonb_build_object('currency_code',code,'usd_per_unit',p_usd_per_unit,'enabled',coalesce(p_enabled,true));
end;
$function$;

CREATE OR REPLACE FUNCTION public.set_zoonl_cashout_password(p_password text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth', 'extensions'
AS $function$;
declare uid uuid:=auth.uid(); inserted_uid uuid;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if length(coalesce(p_password,''))<8 or length(p_password)>64 then return jsonb_build_object('success',false,'code','PASSWORD_LENGTH'); end if;
  if not exists(select 1 from public.host_applications where user_id=uid and application_status='approved')
     or not exists(select 1 from public.host_verification_submissions h where h.user_id=uid and h.verification_status='approved' and h.date_of_birth<=(current_date-interval '18 years')::date) then
    return jsonb_build_object('success',false,'code','APPROVED_ADULT_HOST_REQUIRED');
  end if;
  insert into public.zoonl_cashout_credentials(user_id,password_hash)
  values(uid,extensions.crypt(p_password,extensions.gen_salt('bf',12)))
  on conflict(user_id) do nothing returning user_id into inserted_uid;
  if inserted_uid is null then return jsonb_build_object('success',false,'code','PASSWORD_ALREADY_SET'); end if;
  return jsonb_build_object('success',true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.change_zoonl_cashout_password(p_current_password text, p_new_password text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth', 'extensions'
AS $function$;
declare uid uuid:=auth.uid(); c public.zoonl_cashout_credentials%rowtype; attempts integer;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if length(coalesce(p_new_password,''))<8 or length(p_new_password)>64 then return jsonb_build_object('success',false,'code','PASSWORD_LENGTH'); end if;
  select * into c from public.zoonl_cashout_credentials where user_id=uid for update;
  if not found then return jsonb_build_object('success',false,'code','PASSWORD_NOT_SET'); end if;
  if c.locked_until is not null and c.locked_until>now() then return jsonb_build_object('success',false,'code','PASSWORD_LOCKED','locked_until',c.locked_until); end if;
  if extensions.crypt(coalesce(p_current_password,''),c.password_hash)<>c.password_hash then
    attempts:=c.failed_attempts+1;
    update public.zoonl_cashout_credentials set failed_attempts=attempts,
      locked_until=case when attempts>=5 then now()+interval '15 minutes' else null end
    where user_id=uid;
    return jsonb_build_object('success',false,'code','INVALID_PASSWORD','remaining_attempts',greatest(0,5-attempts));
  end if;
  update public.zoonl_cashout_credentials set password_hash=extensions.crypt(p_new_password,extensions.gen_salt('bf',12)),
    failed_attempts=0,locked_until=null,reset_requested_at=null,updated_at=now()
  where user_id=uid;
  return jsonb_build_object('success',true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_zoonl_cashout_password_reset()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
declare uid uuid:=auth.uid(); owner_id uuid;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  update public.zoonl_cashout_credentials set reset_requested_at=now(),updated_at=now() where user_id=uid;
  select owner_user_id into owner_id from public.owner_control_settings where id=1;
  if owner_id is not null then
    insert into public.user_notifications(user_id,title,body,notification_type,is_read)
    values(owner_id,'Cash Out Password Reset Request','A host has requested a Cash Out password reset. Verify the account before clearing the old password.','cashout_password_reset',false);
  end if;
  return jsonb_build_object('success',true,'message','Reset request sent to ZOONL LIVE Owner Support.');
end;
$function$;

CREATE OR REPLACE FUNCTION public.owner_clear_zoonl_cashout_password(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  if not exists(select 1 from public.zoonl_cashout_credentials where user_id=p_user_id and reset_requested_at is not null) then
    raise exception 'RESET_NOT_REQUESTED';
  end if;
  delete from public.zoonl_cashout_credentials where user_id=p_user_id;
  insert into public.user_notifications(user_id,title,body,notification_type,is_read)
  values(p_user_id,'Cash Out Password Reset Approved','Your old Cash Out password was cleared. Create a new password in the Cash Out screen.','cashout_password_reset',false);
  return jsonb_build_object('success',true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_cashout_dashboard()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
declare
  uid uuid:=auth.uid();
  dash jsonb;
  w bigint:=0;
  rates jsonb;
  wallets_json jsonb;
  conversions jsonb;
  withdrawals jsonb;
  agency jsonb;
  has_password boolean:=false;
  reset_at timestamptz;
  host_ok boolean:=false;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  dash:=public.get_my_earning_dashboard(date_trunc('month',now())::date);
  select coalesce(diamonds,0) into w from public.wallets where user_id=uid;
  w:=coalesce(w,0);
  select exists(select 1 from public.zoonl_cashout_credentials where user_id=uid),
         (select reset_requested_at from public.zoonl_cashout_credentials where user_id=uid)
    into has_password,reset_at;
  select exists(select 1 from public.host_applications a where a.user_id=uid and a.application_status='approved')
     and exists(select 1 from public.host_verification_submissions h where h.user_id=uid and h.verification_status='approved' and h.date_of_birth<=(current_date-interval '18 years')::date)
    into host_ok;
  select coalesce(jsonb_agg(jsonb_build_object('currency_code',currency_code,'usd_per_unit',usd_per_unit) order by currency_code),'[]'::jsonb)
    into rates from public.zoonl_payout_currency_rates where enabled=true;
  select coalesce(jsonb_agg(jsonb_build_object('currency_code',currency_code,'balance',balance) order by currency_code),'[]'::jsonb)
    into wallets_json from public.zoonl_currency_wallets where user_id=uid;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'diamonds_spent',diamonds_spent,'usd_equivalent',usd_equivalent,'currency_code',currency_code,'currency_amount',currency_amount,'created_at',created_at) order by created_at desc),'[]'::jsonb)
    into conversions from (select * from public.zoonl_cashout_conversions where user_id=uid order by created_at desc limit 20) c;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'amount',amount,'currency',currency,'payout_method',payout_method,'request_status',request_status,'admin_note',admin_note,'provider_reference',provider_reference,'created_at',created_at,'paid_at',paid_at) order by created_at desc),'[]'::jsonb)
    into withdrawals from (select * from public.withdrawal_requests where user_id=uid order by created_at desc limit 20) wr;
  select jsonb_build_object('agency_id',a.id,'agency_name',a.agency_name,'agency_code',a.agency_code,'commission_percent',a.commission_percent)
    into agency
  from public.agency_members am join public.agencies a on a.id=am.agency_id
  where am.user_id=uid and am.member_status='active' and a.agency_status='approved'
  order by am.joined_at desc limit 1;
  return jsonb_build_object(
    'has_password',has_password,'password_reset_requested_at',reset_at,'adult_host_approved',host_ok,
    'diamonds_balance',w,'cashout_minimum_usd',dash->'cashout_minimum_usd',
    'minimum_cashout_diamonds',dash->'minimum_cashout_diamonds',
    'rules_enforced',dash->'rules_enforced','valid_days',dash->'valid_days',
    'valid_days_required',dash->'valid_days_required','grace_period_active',dash->'grace_period_active',
    'currency_rates',rates,'currency_wallets',wallets_json,
    'conversions',conversions,'withdrawal_history',withdrawals,'agency',agency
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.convert_zoonl_diamonds_to_wallet(p_diamonds bigint, p_currency_code text, p_password text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth', 'extensions'
AS $function$;
declare
  uid uuid:=auth.uid();
  c public.zoonl_cashout_credentials%rowtype;
  s public.zoonl_earning_settings%rowtype;
  rate numeric(16,8);
  usd numeric(18,2);
  amount numeric(18,2);
  balance bigint;
  agency_id uuid;
  ledger_id uuid;
  conversion_id uuid;
  dash jsonb;
  attempts integer;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_diamonds is null or p_diamonds<=0 then return jsonb_build_object('success',false,'code','INVALID_DIAMOND_AMOUNT'); end if;
  select * into c from public.zoonl_cashout_credentials where user_id=uid for update;
  if not found then return jsonb_build_object('success',false,'code','PASSWORD_NOT_SET'); end if;
  if c.locked_until is not null and c.locked_until>now() then return jsonb_build_object('success',false,'code','PASSWORD_LOCKED','locked_until',c.locked_until); end if;
  if extensions.crypt(coalesce(p_password,''),c.password_hash)<>c.password_hash then
    attempts:=c.failed_attempts+1;
    update public.zoonl_cashout_credentials set failed_attempts=attempts,locked_until=case when attempts>=5 then now()+interval '15 minutes' else null end where user_id=uid;
    return jsonb_build_object('success',false,'code','INVALID_PASSWORD','remaining_attempts',greatest(0,5-attempts));
  end if;
  update public.zoonl_cashout_credentials set failed_attempts=0,locked_until=null where user_id=uid;

  if not exists(select 1 from public.host_applications where user_id=uid and application_status='approved')
     or not exists(select 1 from public.host_verification_submissions h where h.user_id=uid and h.verification_status='approved' and h.date_of_birth<=(current_date-interval '18 years')::date) then
    return jsonb_build_object('success',false,'code','APPROVED_ADULT_HOST_REQUIRED');
  end if;

  select * into s from public.zoonl_earning_settings where id=1;
  dash:=public.get_my_earning_dashboard(date_trunc('month',now())::date);
  if coalesce((dash->>'rules_enforced')::boolean,false)
     and coalesce((dash->>'valid_days')::integer,0)<s.valid_days_required then
    return jsonb_build_object('success',false,'code','VALID_DAYS_REQUIREMENT_NOT_MET','valid_days',dash->'valid_days','required_days',s.valid_days_required);
  end if;

  select usd_per_unit into rate from public.zoonl_payout_currency_rates
  where currency_code=upper(trim(p_currency_code)) and enabled=true;
  if rate is null then return jsonb_build_object('success',false,'code','CURRENCY_NOT_ENABLED'); end if;
  if p_diamonds<ceil(s.cashout_minimum_usd*s.diamonds_per_usd)::bigint then
    return jsonb_build_object('success',false,'code','MINIMUM_CASHOUT_NOT_MET','minimum_diamonds',ceil(s.cashout_minimum_usd*s.diamonds_per_usd)::bigint);
  end if;

  insert into public.wallets(user_id) values(uid) on conflict(user_id) do nothing;
  select diamonds into balance from public.wallets where user_id=uid for update;
  if coalesce(balance,0)<p_diamonds then return jsonb_build_object('success',false,'code','INSUFFICIENT_DIAMONDS','available_diamonds',coalesce(balance,0)); end if;

  usd:=round(p_diamonds/s.diamonds_per_usd,2);
  amount:=round(usd/rate,2);
  if amount<=0 then return jsonb_build_object('success',false,'code','CONVERSION_AMOUNT_TOO_SMALL'); end if;

  select a.id into agency_id
  from public.agency_members am join public.agencies a on a.id=am.agency_id
  where am.user_id=uid and am.member_status='active' and a.agency_status='approved'
  order by am.joined_at desc limit 1;

  insert into public.zoonl_earning_ledger(
    user_id,agency_id,event_type,source_date,gross_diamonds,agency_commission_diamonds,
    streamer_diamonds,platform_retained_diamonds,metadata
  ) values(
    uid,agency_id,'cashout_debit',(now() at time zone 'UTC')::date,p_diamonds,0,0,0,
    jsonb_build_object('currency_code',upper(trim(p_currency_code)),'usd_equivalent',usd,'currency_amount',amount,'usd_per_unit',rate)
  ) returning id into ledger_id;

  update public.wallets set diamonds=diamonds-p_diamonds,updated_at=now() where user_id=uid;

  insert into public.zoonl_currency_wallets(user_id,currency_code,balance)
  values(uid,upper(trim(p_currency_code)),amount)
  on conflict(user_id,currency_code) do update set balance=public.zoonl_currency_wallets.balance+excluded.balance,updated_at=now();

  insert into public.zoonl_cashout_conversions(user_id,agency_id,diamonds_spent,usd_equivalent,currency_code,currency_amount,usd_per_unit,earning_ledger_id)
  values(uid,agency_id,p_diamonds,usd,upper(trim(p_currency_code)),amount,rate,ledger_id)
  returning id into conversion_id;

  update public.zoonl_earning_ledger set metadata=metadata||jsonb_build_object('conversion_id',conversion_id) where id=ledger_id;
  insert into public.wallet_transactions(user_id,transaction_type,currency,amount,reference_id,description)
  values(uid,'cashout_conversion','diamonds',-p_diamonds,ledger_id,'Converted Diamonds into '||upper(trim(p_currency_code))||' wallet');

  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(uid,'Cash Out Conversion Complete',
    p_diamonds::text||' Diamonds were converted into '||amount::text||' '||upper(trim(p_currency_code))||' wallet balance.',
    'cashout_conversion',conversion_id,false);

  return jsonb_build_object('success',true,'conversion_id',conversion_id,'diamonds_spent',p_diamonds,
    'usd_equivalent',usd,'currency_code',upper(trim(p_currency_code)),'currency_amount',amount,
    'usd_per_unit',rate,'agency_id',agency_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_zoonl_withdrawal(p_currency_code text, p_amount numeric, p_payout_method text, p_payout_details jsonb, p_password text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth', 'extensions'
AS $function$;
declare
 uid uuid:=auth.uid();
 c public.zoonl_cashout_credentials%rowtype;
 rate numeric(16,8);
 v_balance numeric(18,2);
 usd numeric(18,2);
 req_id uuid;
 agency_id uuid;
 attempts integer;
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
 if c.locked_until is not null and c.locked_until>now() then return jsonb_build_object('success',false,'code','PASSWORD_LOCKED','locked_until',c.locked_until); end if;
 if extensions.crypt(coalesce(p_password,''),c.password_hash)<>c.password_hash then
   attempts:=c.failed_attempts+1;
   update public.zoonl_cashout_credentials set failed_attempts=attempts,
     locked_until=case when attempts>=5 then now()+interval '15 minutes' else null end
   where user_id=uid;
   return jsonb_build_object('success',false,'code','INVALID_PASSWORD','remaining_attempts',greatest(0,5-attempts));
 end if;
 update public.zoonl_cashout_credentials set failed_attempts=0,locked_until=null where user_id=uid;

 if not exists(select 1 from public.host_applications where user_id=uid and application_status='approved')
    or not exists(select 1 from public.host_verification_submissions h where h.user_id=uid and h.verification_status='approved' and h.date_of_birth<=(current_date-interval '18 years')::date) then
   return jsonb_build_object('success',false,'code','APPROVED_ADULT_HOST_REQUIRED');
 end if;
 select usd_per_unit into rate from public.zoonl_payout_currency_rates where currency_code=code and enabled=true;
 if rate is null then return jsonb_build_object('success',false,'code','CURRENCY_NOT_ENABLED'); end if;
 select cw.balance into v_balance
 from public.zoonl_currency_wallets cw
 where cw.user_id=uid and cw.currency_code=code
 for update;
 if coalesce(v_balance,0)<p_amount then
   return jsonb_build_object('success',false,'code','INSUFFICIENT_CURRENCY_WALLET','available_balance',coalesce(v_balance,0));
 end if;
 usd:=round(p_amount*rate,2);
 select a.id into agency_id
 from public.agency_members am join public.agencies a on a.id=am.agency_id
 where am.user_id=uid and am.member_status='active' and a.agency_status='approved'
 order by am.joined_at desc limit 1;

 update public.zoonl_currency_wallets cw
 set balance=cw.balance-p_amount,updated_at=now()
 where cw.user_id=uid and cw.currency_code=code;

 insert into public.withdrawal_requests(
  user_id,amount,currency,payout_method,payout_details,request_status,
  agency_id,usd_equivalent,currency_rate,requested_diamonds
 ) values(
  uid,p_amount,code,trim(p_payout_method),p_payout_details,'pending',
  agency_id,usd,rate,ceil(usd*(select diamonds_per_usd from public.zoonl_earning_settings where id=1))::bigint
 ) returning id into req_id;

 insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
 values(uid,'Withdrawal Request Submitted','Your withdrawal request is pending Owner review. No external payment has been marked as sent.','withdrawal_request',req_id,false);

 return jsonb_build_object('success',true,'request_id',req_id,'amount',p_amount,'currency',code,'usd_equivalent',usd,'request_status','pending');
end;
$function$;

CREATE OR REPLACE FUNCTION public.owner_review_zoonl_withdrawal(p_request_id uuid, p_decision text, p_note text DEFAULT NULL::text, p_provider_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
declare
 uid uuid:=auth.uid();
 req public.withdrawal_requests%rowtype;
 decision text:=lower(trim(coalesce(p_decision,'')));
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
   on conflict(user_id,currency_code) do update set balance=public.zoonl_currency_wallets.balance+excluded.balance,updated_at=now();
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
   case when decision='paid' then 'Owner marked your withdrawal as paid. Check the payout reference in your history.'
        when decision='approved' then 'Your withdrawal was approved and is awaiting payout processing.'
        when decision='rejected' then 'Your withdrawal was rejected and the amount was returned to your currency wallet.'
        else 'Your withdrawal is under review.' end,
   'withdrawal_update',p_request_id,false);

 insert into public.admin_audit_logs(admin_id,action_type,target_table,target_id,action_details)
 values(uid,'withdrawal_'||decision,'withdrawal_requests',p_request_id,
   jsonb_build_object('user_id',req.user_id,'amount',req.amount,'currency',req.currency,'provider_reference',p_provider_reference,'note',p_note));

 return jsonb_build_object('success',true,'request_id',p_request_id,'request_status',decision);
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_owner_cashout_password_reset_requests()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
begin
 if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 if not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 return coalesce((
  select jsonb_agg(jsonb_build_object(
    'user_id',c.user_id,'display_name',coalesce(p.display_name,p.username,'ZOONL User'),
    'zoonl_id',upp.zoonl_id,'reset_requested_at',c.reset_requested_at
  ) order by c.reset_requested_at desc)
  from public.zoonl_cashout_credentials c
  left join public.profiles p on p.id=c.user_id
  left join public.user_public_profiles upp on upp.user_id=c.user_id
  where c.reset_requested_at is not null
 ),'[]'::jsonb);
end;
$function$;

revoke all on function public.get_my_cashout_dashboard() from public,anon;
revoke all on function public.set_zoonl_cashout_password(text) from public,anon,authenticated;
revoke all on function public.change_zoonl_cashout_password(text,text) from public,anon,authenticated;
revoke all on function public.request_zoonl_cashout_password_reset() from public,anon,authenticated;
revoke all on function public.owner_clear_zoonl_cashout_password(uuid) from public,anon,authenticated;
revoke all on function public.owner_upsert_zoonl_payout_currency_rate(text,numeric,boolean) from public,anon,authenticated;
revoke all on function public.convert_zoonl_diamonds_to_wallet(bigint,text,text) from public,anon,authenticated;
revoke all on function public.request_zoonl_withdrawal(text,numeric,text,jsonb,text) from public,anon,authenticated;
revoke all on function public.owner_review_zoonl_withdrawal(uuid,text,text,text) from public,anon,authenticated;
revoke all on function public.get_owner_cashout_password_reset_requests() from public,anon,authenticated;
grant execute on function public.get_my_cashout_dashboard() to authenticated;
grant execute on function public.set_zoonl_cashout_password(text) to authenticated;
grant execute on function public.change_zoonl_cashout_password(text,text) to authenticated;
grant execute on function public.request_zoonl_cashout_password_reset() to authenticated;
grant execute on function public.owner_clear_zoonl_cashout_password(uuid) to authenticated;
grant execute on function public.owner_upsert_zoonl_payout_currency_rate(text,numeric,boolean) to authenticated;
grant execute on function public.convert_zoonl_diamonds_to_wallet(bigint,text,text) to authenticated;
grant execute on function public.request_zoonl_withdrawal(text,numeric,text,jsonb,text) to authenticated;
grant execute on function public.owner_review_zoonl_withdrawal(uuid,text,text,text) to authenticated;
grant execute on function public.get_owner_cashout_password_reset_requests() to authenticated;
