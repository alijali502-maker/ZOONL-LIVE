-- Apply the same agency top-up bonus behavior as the live database.
create or replace function public.zoonl_grant_topup_membership(p_user_id uuid,p_base_coins bigint)
returns jsonb language plpgsql security definer
set search_path to 'pg_catalog','public','auth'
as $function$
declare v_tier_id integer; v_tier_name text; v_days integer:=5;
begin
 if p_user_id is null or p_base_coins is null then return jsonb_build_object('granted',false); end if;
 if p_base_coins>=5000000 then v_tier_id:=7; v_tier_name:='VVIP';
 elsif p_base_coins>=500000 then v_tier_id:=4; v_tier_name:='SVIP';
 else return jsonb_build_object('granted',false); end if;
 insert into public.user_prime_memberships(user_id,prime_tier_id,started_at,expires_at,is_active)
 values(p_user_id,v_tier_id,now(),now()+make_interval(days=>v_days),true);
 return jsonb_build_object('granted',true,'membership',v_tier_name,'duration_days',v_days,'prime_tier_id',v_tier_id);
end;
$function$;

-- Agency stock is debited by base coins; offer bonus is system-funded and is credited to the recipient.
create or replace function public.agency_sell_topup_coins(p_agency_id uuid,p_receiver_zoonl_id text,p_coins bigint,p_pin text)
returns jsonb language plpgsql security definer
set search_path to 'pg_catalog','public','auth','extensions'
as $function$
declare
 v_uid uuid:=auth.uid(); v_member public.agency_members%rowtype; v_receiver_id uuid;
 v_receiver_name text; v_receiver_zoonl_id text; v_remaining bigint; v_wallet_tx_id uuid;
 v_ledger_id uuid; v_agency_name text; v_rate numeric(18,2); v_amount_usd numeric(18,2);
 v_transaction_number text; v_message text; v_security public.topup_agent_security%rowtype;
 v_commission_percent numeric(5,2); v_commission_usd numeric(18,2);
 v_bonus_percent numeric(5,2):=0; v_bonus_coins bigint:=0; v_total bigint;
 v_offer public.zoonl_topup_offer_settings%rowtype; v_membership jsonb;
begin
 if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
 if p_coins is null or p_coins<=0 then raise exception 'INVALID_TOPUP_AMOUNT'; end if;
 if length(trim(coalesce(p_receiver_zoonl_id,'')))<3 then raise exception 'RECIPIENT_ZOONL_ID_REQUIRED'; end if;
 if p_pin is null or p_pin !~ '^[0-9]{6}$' then raise exception 'AGENT_PIN_REQUIRED'; end if;
 select coins_per_usd into v_rate from public.zoonl_earning_settings where id=1;
 if v_rate is null or v_rate<=0 then raise exception 'COIN_RATE_UNAVAILABLE'; end if;
 select am.* into v_member from public.agency_members am join public.agencies a on a.id=am.agency_id
 where am.agency_id=p_agency_id and am.user_id=v_uid and am.is_topup_agent=true and am.member_status='active'
 and a.agency_status='approved' and a.agency_type in ('topup','both') for update of am;
 if not found then raise exception 'TOPUP_AGENT_ACCESS_REQUIRED'; end if;
 if coalesce(v_member.topup_balance_coins,0)<p_coins then raise exception 'INSUFFICIENT_TOPUP_STOCK'; end if;
 select * into v_security from public.topup_agent_security where agency_member_id=v_member.id for update;
 if not found then return jsonb_build_object('success',false,'error','AGENT_PIN_NOT_SET'); end if;
 if v_security.locked_until is not null and v_security.locked_until>now() then return jsonb_build_object('success',false,'error','AGENT_PIN_LOCKED'); end if;
 if extensions.crypt(p_pin,v_security.pin_hash)<>v_security.pin_hash then
  update public.topup_agent_security set failed_attempts=failed_attempts+1,
   locked_until=case when failed_attempts+1>=5 then now()+interval '15 minutes' else null end,updated_at=now() where id=v_security.id;
  return jsonb_build_object('success',false,'error',case when v_security.failed_attempts+1>=5 then 'AGENT_PIN_LOCKED' else 'AGENT_PIN_INVALID' end);
 end if;
 update public.topup_agent_security set failed_attempts=0,locked_until=null,updated_at=now() where id=v_security.id;
 select upp.user_id,coalesce(upp.display_name,upp.username,p.display_name,p.username,'ZOONL User'),upp.zoonl_id
 into v_receiver_id,v_receiver_name,v_receiver_zoonl_id from public.user_public_profiles upp
 left join public.profiles p on p.id=upp.user_id where upp.zoonl_id=trim(p_receiver_zoonl_id) limit 1;
 if v_receiver_id is null then raise exception 'RECIPIENT_ZOONL_ID_NOT_FOUND'; end if;
 if v_receiver_id=v_uid then raise exception 'CANNOT_TOPUP_SELF'; end if;
 select agency_name into v_agency_name from public.agencies where id=p_agency_id;
 v_amount_usd:=round(p_coins::numeric/v_rate,2);
 v_commission_percent:=coalesce(v_member.topup_agent_commission_percent,0);
 v_commission_usd:=round(v_amount_usd*v_commission_percent/100,2);
 select * into v_offer from public.zoonl_topup_offer_settings where id=true;
 if found and v_offer.is_enabled and (v_offer.starts_at is null or v_offer.starts_at<=now()) and (v_offer.ends_at is null or v_offer.ends_at>=now()) then
  if p_coins>=v_offer.tier_3_min_coins then v_bonus_percent:=v_offer.tier_3_bonus_percent;
  elsif p_coins>=v_offer.tier_2_min_coins then v_bonus_percent:=v_offer.tier_2_bonus_percent;
  elsif p_coins>=v_offer.tier_1_min_coins then v_bonus_percent:=v_offer.tier_1_bonus_percent; end if;
 end if;
 v_bonus_coins:=round(p_coins*v_bonus_percent/100)::bigint; v_total:=p_coins+v_bonus_coins;
 insert into public.wallets(user_id,coins,diamonds) values(v_receiver_id,v_total,0)
 on conflict(user_id) do update set coins=public.wallets.coins+excluded.coins,updated_at=now();
 update public.agency_members set topup_balance_coins=coalesce(topup_balance_coins,0)-p_coins where id=v_member.id returning topup_balance_coins into v_remaining;
 insert into public.wallet_transactions(user_id,transaction_type,currency,amount,description)
 values(v_receiver_id,'agency_topup_purchase','coins',v_total,'ZOONL LIVE • '||coalesce(v_agency_name,'Official Agency')||
 ' • Agent #'||v_member.official_topup_id::text||' • ZOONL ID '||v_receiver_zoonl_id||
 ' • Base '||p_coins::text||' • Bonus '||v_bonus_percent::text||'% (+'||v_bonus_coins::text||')') returning id into v_wallet_tx_id;
 insert into public.topup_agent_transactions(agency_id,agency_member_id,agent_user_id,official_topup_id,receiver_user_id,coins,wallet_transaction_id,amount_usd,coins_per_usd,agency_name_snapshot,receiver_zoonl_id_snapshot)
 values(p_agency_id,v_member.id,v_uid,v_member.official_topup_id,v_receiver_id,p_coins,v_wallet_tx_id,v_amount_usd,v_rate,v_agency_name,v_receiver_zoonl_id) returning id into v_ledger_id;
 insert into public.topup_agent_commission_ledger(agency_member_id,agent_user_id,agency_id,topup_transaction_id,sale_amount_usd,commission_percent,commission_usd)
 values(v_member.id,v_uid,p_agency_id,v_ledger_id,v_amount_usd,v_commission_percent,v_commission_usd);
 v_membership:=public.zoonl_grant_topup_membership(v_receiver_id,p_coins);
 v_transaction_number:='TOP-'||upper(substr(v_ledger_id::text,1,8));
 v_message:=concat_ws(E'\\n','ZOONL LIVE • TOP-UP RECEIVED','Status: COMPLETED','Base coins: '||p_coins::text,
 'Bonus: '||v_bonus_percent::text||'% (+'||v_bonus_coins::text||')','Total coins credited: '||v_total::text,
 'USD value: $'||to_char(v_amount_usd,'FM999999990.00'),'Agency: '||coalesce(v_agency_name,'Official Agency'),
 'Official Agent ID: #'||v_member.official_topup_id::text,'Transaction: '||v_transaction_number,
 case when coalesce((v_membership->>'granted')::boolean,false) then (v_membership->>'membership')||' membership active for 5 days.' else null end);
 insert into public.private_messages(sender_id,receiver_id,message,message_type,is_read,delivered_at)
 values(v_uid,v_receiver_id,v_message,'topup',false,now());
 return jsonb_build_object('success',true,'receiver_zoonl_id',v_receiver_zoonl_id,'receiver_name',v_receiver_name,
 'receiver_avatar_url',(select avatar_url from public.user_public_profiles where user_id=v_receiver_id),
 'base_coins',p_coins,'bonus_percent',v_bonus_percent,'bonus_coins',v_bonus_coins,'coins_credited',v_total,
 'amount_usd',v_amount_usd,'coins_per_usd',v_rate,'agency_name',v_agency_name,'official_topup_id',v_member.official_topup_id,
 'topup_balance_coins',v_remaining,'topup_transaction_id',v_ledger_id,'transaction_number',v_transaction_number,
 'wallet_transaction_id',v_wallet_tx_id,'commission_percent',v_commission_percent,'commission_usd',v_commission_usd,
 'membership',v_membership,'status','COMPLETED');
end;
$function$;
