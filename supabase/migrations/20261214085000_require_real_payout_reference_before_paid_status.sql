-- Require a real payment-provider reference before an Owner can mark a withdrawal paid.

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
  owner_uid uuid;
  owner_balance numeric(18,2);
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  if decision not in ('under_review','approved','rejected','paid') then raise exception 'INVALID_DECISION'; end if;
  select * into req from public.withdrawal_requests where id=p_request_id for update;
  if not found then raise exception 'WITHDRAWAL_NOT_FOUND'; end if;
  if decision='paid' and nullif(trim(coalesce(p_provider_reference,'')),'') is null then
    raise exception 'PAYOUT_REFERENCE_REQUIRED';
  end if;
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

  if decision='paid' and coalesce(req.fee_amount,0)>0 then
    select user_id into owner_uid
    from public.user_public_profiles where zoonl_id::text='10001' limit 1;
    if owner_uid is null then raise exception 'ZOONL_OWNER_ACCOUNT_NOT_FOUND'; end if;
    insert into public.zoonl_currency_wallets(user_id,currency_code,balance)
    values(owner_uid,req.currency,req.fee_amount)
    on conflict(user_id,currency_code) do update
      set balance=public.zoonl_currency_wallets.balance+excluded.balance,updated_at=now();
    select balance into owner_balance from public.zoonl_currency_wallets
    where user_id=owner_uid and currency_code=req.currency;
    insert into public.zoonl_currency_wallet_transactions(
      user_id,currency_code,transaction_type,amount,balance_after,reference_id,description
    ) values(
      owner_uid,req.currency,'withdrawal_fee_credit',req.fee_amount,owner_balance,req.id,
      'ZOONL LIVE 1% withdrawal processing fee'
    );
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
;
