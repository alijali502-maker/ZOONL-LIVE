
create table if not exists public.zoonl_currency_wallet_transactions (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 currency_code text not null references public.zoonl_payout_currency_rates(currency_code),
 transaction_type text not null check(transaction_type in ('cashout_conversion_credit','withdrawal_debit','withdrawal_refund','basic_salary_credit')),
 amount numeric(18,2) not null,
 balance_after numeric(18,2) not null check(balance_after>=0),
 reference_id uuid,
 description text,
 created_at timestamptz not null default now()
);
create unique index if not exists zoonl_currency_wallet_tx_reference_uidx on public.zoonl_currency_wallet_transactions(reference_id,transaction_type) where reference_id is not null;
create index if not exists zoonl_currency_wallet_tx_user_date_idx on public.zoonl_currency_wallet_transactions(user_id,created_at desc);
alter table public.zoonl_currency_wallet_transactions enable row level security;
revoke all on public.zoonl_currency_wallet_transactions from anon,authenticated;
CREATE OR REPLACE FUNCTION public.convert_zoonl_diamonds_to_wallet(p_diamonds bigint, p_currency_code text, p_password text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth', 'extensions'
AS $function$
declare
  uid uuid:=auth.uid();
  c public.zoonl_cashout_credentials%rowtype;
  s public.zoonl_earning_settings%rowtype;
  rate numeric(16,8);
  usd numeric(18,2);
  amount numeric(18,2);
  balance bigint;
  v_currency_balance numeric(18,2);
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

  select cw.balance into v_currency_balance from public.zoonl_currency_wallets cw where cw.user_id=uid and cw.currency_code=upper(trim(p_currency_code));
  insert into public.zoonl_currency_wallet_transactions(user_id,currency_code,transaction_type,amount,balance_after,reference_id,description)
  values(uid,upper(trim(p_currency_code)),'cashout_conversion_credit',amount,v_currency_balance,conversion_id,'Diamonds converted into currency wallet');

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
$function$
;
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

 select cw.balance into v_balance_after from public.zoonl_currency_wallets cw
 where cw.user_id=uid and cw.currency_code=code;
 insert into public.zoonl_currency_wallet_transactions(user_id,currency_code,transaction_type,amount,balance_after,reference_id,description)
 values(uid,code,'withdrawal_debit',-p_amount,v_balance_after,req_id,'Currency wallet withdrawal request reserved');

 insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
 values(uid,'Withdrawal Request Submitted','Your withdrawal request is pending Owner review. No external payment has been marked as sent.','withdrawal_request',req_id,false);

 return jsonb_build_object('success',true,'request_id',req_id,'amount',p_amount,'currency',code,'usd_equivalent',usd,'request_status','pending');
end;
$function$
;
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
   on conflict(user_id,currency_code) do update set balance=public.zoonl_currency_wallets.balance+excluded.balance,updated_at=now();
   select cw.balance into v_balance_after from public.zoonl_currency_wallets cw where cw.user_id=req.user_id and cw.currency_code=req.currency;
   insert into public.zoonl_currency_wallet_transactions(user_id,currency_code,transaction_type,amount,balance_after,reference_id,description)
   values(req.user_id,req.currency,'withdrawal_refund',req.amount,v_balance_after,req.id,'Rejected withdrawal returned to currency wallet');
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
$function$
;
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
  select coalesce(jsonb_agg(jsonb_build_object(
    'currency_code',ct.currency_code,'transaction_type',ct.transaction_type,
    'amount',ct.amount,'balance_after',ct.balance_after,'description',ct.description,
    'created_at',ct.created_at
  ) order by ct.created_at desc),'[]'::jsonb)
  into currency_transactions
  from (select * from public.zoonl_currency_wallet_transactions where user_id=uid order by created_at desc limit 50) ct;

  select jsonb_build_object('agency_id',a.id,'agency_name',a.agency_name,'agency_code',a.agency_code,'commission_percent',a.commission_percent)
    into agency
  from public.agency_members am join public.agencies a on a.id=am.agency_id
  where am.user_id=uid and am.member_status='active' and a.agency_status='approved'
  order by am.joined_at desc limit 1;
  return jsonb_build_object(
    'has_password',has_password,'password_reset_requested_at',reset_at,'adult_host_approved',host_ok,
    'diamonds_balance',w,'cashout_minimum_usd',dash->'cashout_minimum_usd',
    'minimum_cashout_diamonds',dash->'minimum_cashout_diamonds',
    'diamonds_per_usd',dash->'diamonds_per_usd',
    'rules_enforced',dash->'rules_enforced','valid_days',dash->'valid_days',
    'valid_days_required',dash->'valid_days_required','grace_period_active',dash->'grace_period_active',
    'currency_rates',rates,'currency_wallets',wallets_json,
    'conversions',conversions,'withdrawal_history',withdrawals,'currency_transactions',currency_transactions,'agency',agency
  );
end;
$function$
;
revoke all on function public.convert_zoonl_diamonds_to_wallet(bigint,text,text) from public,anon,authenticated;
revoke all on function public.request_zoonl_withdrawal(text,numeric,text,jsonb,text) from public,anon,authenticated;
revoke all on function public.owner_review_zoonl_withdrawal(uuid,text,text,text) from public,anon,authenticated;
revoke all on function public.get_my_cashout_dashboard() from public,anon;
grant execute on function public.convert_zoonl_diamonds_to_wallet(bigint,text,text) to authenticated;
grant execute on function public.request_zoonl_withdrawal(text,numeric,text,jsonb,text) to authenticated;
grant execute on function public.owner_review_zoonl_withdrawal(uuid,text,text,text) to authenticated;
grant execute on function public.get_my_cashout_dashboard() to authenticated;
