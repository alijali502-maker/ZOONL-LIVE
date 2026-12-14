-- Owner/Admin allocations to top-up agent stock apply the same public offer tiers.
create or replace function public.owner_allocate_topup_agent_coins(p_member_id uuid,p_coins bigint)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public','auth'
as $function$
declare v_member public.agency_members%rowtype; v_new_balance bigint; v_pct numeric(5,2):=0; v_bonus bigint:=0; v_total bigint; v_offer public.zoonl_topup_offer_settings%rowtype;
begin
 if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 if p_coins is null or p_coins<=0 then raise exception 'INVALID_TOPUP_STOCK_AMOUNT'; end if;
 select am.* into v_member from public.agency_members am join public.agencies a on a.id=am.agency_id
 where am.id=p_member_id and am.is_topup_agent=true and am.member_status='active' and a.agency_status='approved'
 and a.agency_type in ('topup','both') for update of am;
 if not found then raise exception 'TOPUP_AGENT_NOT_FOUND'; end if;
 select * into v_offer from public.zoonl_topup_offer_settings where id=true;
 if found and v_offer.is_enabled and (v_offer.starts_at is null or v_offer.starts_at<=now()) and (v_offer.ends_at is null or v_offer.ends_at>=now()) then
  if p_coins>=v_offer.tier_3_min_coins then v_pct:=v_offer.tier_3_bonus_percent;
  elsif p_coins>=v_offer.tier_2_min_coins then v_pct:=v_offer.tier_2_bonus_percent;
  elsif p_coins>=v_offer.tier_1_min_coins then v_pct:=v_offer.tier_1_bonus_percent; end if;
 end if;
 v_bonus:=round(p_coins*v_pct/100)::bigint; v_total:=p_coins+v_bonus;
 if coalesce(v_member.topup_balance_coins,0)::numeric+v_total::numeric>9223372036854775807::numeric then raise exception 'TOPUP_STOCK_OVERFLOW'; end if;
 update public.agency_members set topup_balance_coins=coalesce(topup_balance_coins,0)+v_total where id=p_member_id returning topup_balance_coins into v_new_balance;
 insert into public.user_notifications(user_id,title,body,notification_type) values(v_member.user_id,'Official Top-up Stock Allocated',
 'Base stock: '||p_coins::text||' • Bonus: '||v_pct::text||'% (+'||v_bonus::text||') • Total added: '||v_total::text||' Coins. Available stock: '||v_new_balance::text||' Coins.','topup_agent_stock');
 insert into public.admin_audit_logs(admin_id,action_type,target_table,target_id,action_details)
 values(auth.uid(),'owner_topup_agent_stock_allocated','agency_members',p_member_id,
 jsonb_build_object('agency_id',v_member.agency_id,'official_topup_id',v_member.official_topup_id,'base_coins',p_coins,'bonus_percent',v_pct,'bonus_coins',v_bonus,'allocated_coins',v_total,'new_stock',v_new_balance));
 return jsonb_build_object('success',true,'member_id',p_member_id,'official_topup_id',v_member.official_topup_id,'base_coins',p_coins,'bonus_percent',v_pct,'bonus_coins',v_bonus,'allocated_coins',v_total,'topup_balance_coins',v_new_balance);
end;
$function$;

create or replace function public.admin_allocate_topup_agent_coins(p_member_id uuid,p_coins bigint)
returns jsonb language plpgsql security definer set search_path to 'pg_catalog','public','auth'
as $function$
declare v_uid uuid:=auth.uid(); v_max bigint; v_daily bigint; v_used bigint; v_member public.agency_members%rowtype;
 v_new_balance bigint; v_owner uuid; v_pct numeric(5,2):=0; v_bonus bigint:=0; v_total bigint; v_offer public.zoonl_topup_offer_settings%rowtype;
begin
 if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
 if not public.is_zoonl_admin_allowed('manage_topups') then raise exception 'ADMIN_TOPUP_PERMISSION_REQUIRED'; end if;
 if p_coins is null or p_coins<=0 then raise exception 'INVALID_TOPUP_STOCK_AMOUNT'; end if;
 select owner_user_id into v_owner from public.owner_control_settings where id=1;
 select max_coins_per_transaction,daily_coin_limit into v_max,v_daily from public.owner_admin_permissions
 where admin_user_id=v_uid and permission_key='manage_topups' and is_allowed=true and granted_by=v_owner;
 if v_max is null or v_daily is null or v_max<=0 or v_daily<=0 then raise exception 'ADMIN_TOPUP_LIMITS_NOT_CONFIGURED'; end if;
 if p_coins>v_max then raise exception 'ADMIN_TRANSACTION_LIMIT_EXCEEDED'; end if;
 select am.* into v_member from public.agency_members am join public.agencies a on a.id=am.agency_id
 where am.id=p_member_id and am.is_topup_agent=true and am.member_status='active' and a.agency_status='approved'
 and a.agency_type in ('topup','both') for update of am;
 if not found then raise exception 'TOPUP_AGENT_NOT_FOUND'; end if;
 insert into public.admin_topup_usage(admin_user_id,usage_date,coins_added) values(v_uid,current_date,p_coins)
 on conflict(admin_user_id,usage_date) do update set coins_added=public.admin_topup_usage.coins_added+excluded.coins_added,updated_at=now()
 where public.admin_topup_usage.coins_added+excluded.coins_added<=v_daily returning coins_added into v_used;
 if v_used is null then raise exception 'ADMIN_DAILY_LIMIT_EXCEEDED'; end if;
 select * into v_offer from public.zoonl_topup_offer_settings where id=true;
 if found and v_offer.is_enabled and (v_offer.starts_at is null or v_offer.starts_at<=now()) and (v_offer.ends_at is null or v_offer.ends_at>=now()) then
  if p_coins>=v_offer.tier_3_min_coins then v_pct:=v_offer.tier_3_bonus_percent;
  elsif p_coins>=v_offer.tier_2_min_coins then v_pct:=v_offer.tier_2_bonus_percent;
  elsif p_coins>=v_offer.tier_1_min_coins then v_pct:=v_offer.tier_1_bonus_percent; end if;
 end if;
 v_bonus:=round(p_coins*v_pct/100)::bigint; v_total:=p_coins+v_bonus;
 update public.agency_members set topup_balance_coins=coalesce(topup_balance_coins,0)+v_total where id=p_member_id returning topup_balance_coins into v_new_balance;
 insert into public.user_notifications(user_id,title,body,notification_type) values(v_member.user_id,'Official Top-up Stock Allocated',
 'Admin base stock: '||p_coins::text||' • Bonus: '||v_pct::text||'% (+'||v_bonus::text||') • Total added: '||v_total::text||' Coins. Available stock: '||v_new_balance::text||' Coins.','topup_agent_stock');
 insert into public.admin_audit_logs(admin_id,action_type,target_table,target_id,action_details)
 values(v_uid,'admin_topup_agent_stock_allocated','agency_members',p_member_id,
 jsonb_build_object('agency_id',v_member.agency_id,'base_coins',p_coins,'bonus_percent',v_pct,'bonus_coins',v_bonus,'allocated_coins',v_total,'new_stock',v_new_balance,'daily_used',v_used,'daily_limit',v_daily));
 return jsonb_build_object('success',true,'member_id',p_member_id,'base_coins',p_coins,'bonus_percent',v_pct,'bonus_coins',v_bonus,'allocated_coins',v_total,'topup_balance_coins',v_new_balance,'daily_used',v_used,'daily_limit',v_daily);
end;
$function$;
