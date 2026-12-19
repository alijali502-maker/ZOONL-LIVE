-- Server-side bonus and 5-day membership for Owner/Admin direct top-ups.
create or replace function public.zoonl_grant_topup_membership(p_user_id uuid,p_base_coins bigint)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public','auth'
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

create or replace function public.add_zoonl_coins(p_zoonl_id text,p_amount bigint,p_description text default null)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public','auth'
as $function$
declare
 v_actor uuid:=auth.uid(); v_owner uuid; v_target uuid; v_current_coins bigint; v_new_balance bigint;
 v_transaction_type text; v_max_per_tx bigint; v_daily_limit bigint; v_daily_used bigint;
 v_source_label text; v_wallet_tx uuid; v_bonus_percent numeric(5,2):=0; v_bonus_coins bigint:=0;
 v_total bigint; v_offer public.zoonl_topup_offer_settings%rowtype; v_membership jsonb;
begin
 if v_actor is null then raise exception 'LOGIN_REQUIRED'; end if;
 if p_zoonl_id is null or btrim(p_zoonl_id)!~'^[0-9]+$' then raise exception 'INVALID_ZOONL_ID'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'INVALID_COIN_AMOUNT'; end if;
 select owner_user_id into v_owner from public.owner_control_settings where id=1;
 if v_owner is null then raise exception 'OWNER_NOT_CONFIGURED'; end if;
 if public.is_zoonl_owner() then v_transaction_type:='owner_topup'; v_source_label:='Owner';
 else
  select max_coins_per_transaction,daily_coin_limit into v_max_per_tx,v_daily_limit
  from public.owner_admin_permissions where admin_user_id=v_actor and permission_key='manage_topups'
  and is_allowed=true and granted_by=v_owner for update;
  if not found then raise exception 'TOPUP_PERMISSION_DENIED'; end if;
  if v_max_per_tx is null or v_daily_limit is null or v_max_per_tx<=0 or v_daily_limit<=0 then raise exception 'ADMIN_TOPUP_LIMITS_NOT_CONFIGURED'; end if;
  if p_amount>v_max_per_tx then raise exception 'ADMIN_PER_TRANSACTION_LIMIT_EXCEEDED'; end if;
  insert into public.admin_topup_usage(admin_user_id,usage_date,coins_added) values(v_actor,current_date,0)
  on conflict(admin_user_id,usage_date) do nothing;
  select coins_added into v_daily_used from public.admin_topup_usage where admin_user_id=v_actor and usage_date=current_date for update;
  if coalesce(v_daily_used,0)+p_amount>v_daily_limit then raise exception 'ADMIN_DAILY_TOPUP_LIMIT_EXCEEDED'; end if;
  update public.admin_topup_usage set coins_added=coins_added+p_amount,updated_at=now()
  where admin_user_id=v_actor and usage_date=current_date;
  v_transaction_type:='admin_topup'; v_source_label:='Authorized Admin';
 end if;
 select user_id into v_target from public.user_public_profiles where zoonl_id=btrim(p_zoonl_id);
 if v_target is null then raise exception 'TARGET_USER_NOT_FOUND'; end if;
 select * into v_offer from public.zoonl_topup_offer_settings where id=true;
 if found and v_offer.is_enabled and (v_offer.starts_at is null or v_offer.starts_at<=now()) and (v_offer.ends_at is null or v_offer.ends_at>=now()) then
  if p_amount>=v_offer.tier_3_min_coins then v_bonus_percent:=v_offer.tier_3_bonus_percent;
  elsif p_amount>=v_offer.tier_2_min_coins then v_bonus_percent:=v_offer.tier_2_bonus_percent;
  elsif p_amount>=v_offer.tier_1_min_coins then v_bonus_percent:=v_offer.tier_1_bonus_percent; end if;
 end if;
 v_bonus_coins:=round(p_amount*v_bonus_percent/100)::bigint; v_total:=p_amount+v_bonus_coins;
 insert into public.wallets(user_id) values(v_target) on conflict(user_id) do nothing;
 select coins into v_current_coins from public.wallets where user_id=v_target for update;
 if v_current_coins is null then raise exception 'WALLET_NOT_FOUND'; end if;
 if v_current_coins::numeric+v_total::numeric>9223372036854775807::numeric then raise exception 'COIN_BALANCE_LIMIT_EXCEEDED'; end if;
 v_new_balance:=v_current_coins+v_total;
 update public.wallets set coins=v_new_balance,updated_at=now() where user_id=v_target;
 insert into public.wallet_transactions(user_id,transaction_type,currency,amount,description,actor_user_id)
 values(v_target,v_transaction_type,'coins',v_total,coalesce(nullif(btrim(p_description),''),'ZOONL LIVE • '||upper(v_source_label)||' TOP-UP')||
 ' • Base '||p_amount::text||' • Bonus '||v_bonus_percent::text||'% (+'||v_bonus_coins::text||')',v_actor) returning id into v_wallet_tx;
 v_membership:=public.zoonl_grant_topup_membership(v_target,p_amount);
 insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
 values(v_target,'ZOONL LIVE • '||v_source_label||' Top-up Received',
 'Base: '||p_amount::text||' • Bonus: '||v_bonus_percent::text||'% (+'||v_bonus_coins::text||') • Total credited: '||v_total::text||' Coins. '||
 case when coalesce((v_membership->>'granted')::boolean,false) then (v_membership->>'membership')||' membership active for 5 days.' else '' end,
 case when v_transaction_type='owner_topup' then 'owner_topup_received' else 'admin_topup_received' end,v_wallet_tx,false);
 return jsonb_build_object('success',true,'zoonl_id',btrim(p_zoonl_id),'base_coins',p_amount,'bonus_percent',v_bonus_percent,
 'bonus_coins',v_bonus_coins,'coins_added',v_total,'new_balance',v_new_balance,'transaction_type',v_transaction_type,
 'transaction_id',v_wallet_tx,'membership',v_membership,
 'admin_max_per_transaction',case when v_transaction_type='admin_topup' then v_max_per_tx else null end,
 'admin_daily_limit',case when v_transaction_type='admin_topup' then v_daily_limit else null end);
end;
$function$;
