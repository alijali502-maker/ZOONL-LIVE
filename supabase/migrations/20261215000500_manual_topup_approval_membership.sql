-- Manual top-up approval credits the stored base + bonus exactly once and grants the matching 5-day tier.
create or replace function public.owner_review_manual_topup_request(p_request_id uuid,p_decision text,p_review_note text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public','auth'
as $function$
declare
 v_uid uuid:=auth.uid(); v_request public.manual_topup_requests%rowtype; v_channel public.manual_topup_payment_channels%rowtype;
 v_owner boolean; v_admin boolean; v_max bigint; v_daily bigint; v_used bigint;
 v_decision text:=lower(trim(coalesce(p_decision,''))); v_source_label text; v_zoonl_id text;
 v_wallet_tx_id uuid; v_transaction_number text; v_message text; v_membership jsonb;
begin
 if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
 v_owner:=public.is_zoonl_owner(); v_admin:=public.is_zoonl_admin_allowed('manage_topups');
 if not v_owner and not v_admin then raise exception 'TOPUP_REVIEW_NOT_ALLOWED'; end if;
 if v_decision not in ('approved','rejected') then raise exception 'INVALID_DECISION'; end if;
 select * into v_request from public.manual_topup_requests where id=p_request_id for update;
 if not found then raise exception 'TOPUP_REQUEST_NOT_FOUND'; end if;
 if v_request.request_status<>'pending' then raise exception 'TOPUP_REQUEST_ALREADY_REVIEWED'; end if;
 select * into v_channel from public.manual_topup_payment_channels where id=v_request.payment_channel_id;
 select zoonl_id into v_zoonl_id from public.user_public_profiles where user_id=v_request.user_id;
 v_source_label:=case when v_owner then 'Owner' else 'Authorized Admin' end;
 v_transaction_number:='TOP-'||upper(substr(p_request_id::text,1,8));
 if v_decision='approved' then
  if not v_owner then
   select max_coins_per_transaction,daily_coin_limit into v_max,v_daily from public.owner_admin_permissions
   where admin_user_id=v_uid and permission_key='manage_topups' and is_allowed=true;
   if v_max is null or v_request.coins>v_max then raise exception 'ADMIN_TRANSACTION_LIMIT_EXCEEDED'; end if;
   insert into public.admin_topup_usage(admin_user_id,usage_date,coins_added) values(v_uid,current_date,v_request.coins)
   on conflict(admin_user_id,usage_date) do update
   set coins_added=public.admin_topup_usage.coins_added+excluded.coins_added,updated_at=now()
   where public.admin_topup_usage.coins_added+excluded.coins_added<=v_daily returning coins_added into v_used;
   if v_used is null then raise exception 'ADMIN_DAILY_LIMIT_EXCEEDED'; end if;
  end if;
  insert into public.wallets(user_id,coins,diamonds) values(v_request.user_id,v_request.coins,0)
  on conflict(user_id) do update set coins=public.wallets.coins+excluded.coins,updated_at=now();
  insert into public.wallet_transactions(user_id,transaction_type,currency,amount,reference_id,description)
  values(v_request.user_id,'manual_topup','coins',v_request.coins,p_request_id,
  'ZOONL LIVE • OFFICIAL TOP-UP • '||coalesce(nullif(v_channel.agency_name,''),'ZOONL LIVE')||
  ' • ZOONL ID '||coalesce(v_zoonl_id,'—')||' • Base '||coalesce(v_request.base_coins,v_request.coins)::text||
  ' • Bonus '||coalesce(v_request.bonus_percent,0)::text||'% (+'||coalesce(v_request.bonus_coins,0)::text||')')
  returning id into v_wallet_tx_id;
  v_membership:=public.zoonl_grant_topup_membership(v_request.user_id,coalesce(v_request.base_coins,v_request.coins));
  v_message:='ZOONL LIVE TOP-UP RECEIVED • ZOONL ID '||coalesce(v_zoonl_id,'—')||' • '||
  coalesce(v_request.base_coins,v_request.coins)::text||' base + '||coalesce(v_request.bonus_coins,0)::text||
  ' bonus ('||coalesce(v_request.bonus_percent,0)::text||'%) = '||v_request.coins::text||
  ' Coins ($'||to_char(v_request.amount_usd,'FM999999990.00')||') • Source: '||v_source_label||
  ' • Agency: '||coalesce(nullif(v_channel.agency_name,''),'ZOONL LIVE')||' • Agency ID: '||
  coalesce(nullif(v_channel.agency_zoonl_id,''),'—')||' • Transaction: '||v_transaction_number||' • Status: COMPLETED'||
  case when coalesce((v_membership->>'granted')::boolean,false) then ' • '||(v_membership->>'membership')||' membership active for 5 days.' else '' end;
  insert into public.private_messages(sender_id,receiver_id,message,message_type,is_read,delivered_at)
  values(v_uid,v_request.user_id,v_message,'topup',false,now());
 else
  v_message:='ZOONL LIVE TOP-UP UPDATE • ZOONL ID '||coalesce(v_zoonl_id,'—')||' • Transaction: '||
  v_transaction_number||' • Status: NOT APPROVED'||case when nullif(trim(p_review_note),'') is null then '' else ' • Note: '||trim(p_review_note) end;
  insert into public.private_messages(sender_id,receiver_id,message,message_type,is_read,delivered_at)
  values(v_uid,v_request.user_id,v_message,'topup',false,now());
 end if;
 update public.manual_topup_requests set request_status=v_decision,reviewed_by=v_uid,reviewed_at=now(),
 review_note=coalesce(nullif(trim(p_review_note),''),review_note) where id=p_request_id;
 return jsonb_build_object('success',true,'request_id',p_request_id,'status',v_decision,
 'coins_credited',case when v_decision='approved' then v_request.coins else 0 end,
 'base_coins',v_request.base_coins,'bonus_percent',v_request.bonus_percent,'bonus_coins',v_request.bonus_coins,
 'amount_usd',v_request.amount_usd,'coins_per_usd',v_request.coins_per_usd,
 'transaction_number',v_transaction_number,'wallet_transaction_id',v_wallet_tx_id,'membership',v_membership);
end;
$function$;
