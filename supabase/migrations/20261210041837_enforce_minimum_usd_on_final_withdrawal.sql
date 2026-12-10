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
 if usd<(select cashout_minimum_usd from public.zoonl_earning_settings where id=1) then
   return jsonb_build_object('success',false,'code','MINIMUM_CASHOUT_NOT_MET',
     'minimum_usd',(select cashout_minimum_usd from public.zoonl_earning_settings where id=1));
 end if;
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
revoke all on function public.request_zoonl_withdrawal(text,numeric,text,jsonb,text) from public,anon,authenticated;
grant execute on function public.request_zoonl_withdrawal(text,numeric,text,jsonb,text) to authenticated;
