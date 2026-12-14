create or replace function public.get_my_authorized_topup_agents()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public,auth as $$
declare v_uid uuid:=auth.uid(); v_max bigint; v_daily bigint; v_used bigint; v_agents jsonb;
begin
 if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
 if not public.is_zoonl_admin_allowed('manage_topups') then raise exception 'ADMIN_TOPUP_PERMISSION_REQUIRED'; end if;
 select p.max_coins_per_transaction,p.daily_coin_limit into v_max,v_daily
 from public.owner_admin_permissions p join public.owner_control_settings o on o.id=1 and p.granted_by=o.owner_user_id
 where p.admin_user_id=v_uid and p.permission_key='manage_topups' and p.is_allowed=true;
 if v_max is null or v_max<=0 or v_daily is null or v_daily<=0 then raise exception 'ADMIN_TOPUP_LIMITS_NOT_CONFIGURED'; end if;
 select coalesce(coins_added,0) into v_used from public.admin_topup_usage where admin_user_id=v_uid and usage_date=current_date;
 v_used:=coalesce(v_used,0);
 select coalesce(jsonb_agg(jsonb_build_object('member_id',am.id,'agency_id',a.id,'agency_name',a.agency_name,
 'agency_code',a.agency_code,'agent_name',coalesce(p.display_name,upp.display_name,upp.username,'ZOONL Agent'),
 'agent_zoonl_id',upp.zoonl_id,'official_topup_id',am.official_topup_id,
 'topup_balance_coins',coalesce(am.topup_balance_coins,0)) order by a.agency_name,am.official_topup_id),'[]'::jsonb)
 into v_agents from public.agency_members am join public.agencies a on a.id=am.agency_id
 left join public.profiles p on p.id=am.user_id left join public.user_public_profiles upp on upp.user_id=am.user_id
 where am.is_topup_agent=true and am.member_status='active' and a.agency_status='approved' and a.agency_type in ('topup','both');
 return jsonb_build_object('agents',v_agents,'max_coins_per_transaction',v_max,'daily_coin_limit',v_daily,
 'used_today',v_used,'remaining_today',greatest(0,v_daily-v_used));
end $$;

create or replace function public.admin_allocate_topup_agent_coins(p_member_id uuid,p_coins bigint)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth as $$
declare v_uid uuid:=auth.uid(); v_max bigint; v_daily bigint; v_used bigint;
 v_member public.agency_members%rowtype; v_new_balance bigint; v_owner uuid;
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
 where am.id=p_member_id and am.is_topup_agent=true and am.member_status='active'
 and a.agency_status='approved' and a.agency_type in ('topup','both') for update of am;
 if not found then raise exception 'TOPUP_AGENT_NOT_FOUND'; end if;
 insert into public.admin_topup_usage(admin_user_id,usage_date,coins_added) values(v_uid,current_date,p_coins)
 on conflict(admin_user_id,usage_date) do update
 set coins_added=public.admin_topup_usage.coins_added+excluded.coins_added,updated_at=now()
 where public.admin_topup_usage.coins_added+excluded.coins_added<=v_daily returning coins_added into v_used;
 if v_used is null then raise exception 'ADMIN_DAILY_LIMIT_EXCEEDED'; end if;
 update public.agency_members set topup_balance_coins=coalesce(topup_balance_coins,0)+p_coins
 where id=p_member_id returning topup_balance_coins into v_new_balance;
 insert into public.user_notifications(user_id,title,body,notification_type)
 values(v_member.user_id,'Official Top-up Stock Allocated','An Owner-authorized Admin allocated '||p_coins::text||
 ' Coins to your agency top-up stock. Available stock: '||v_new_balance::text||' Coins.','topup_agent_stock');
 insert into public.admin_audit_logs(admin_id,action_type,target_table,target_id,action_details)
 values(v_uid,'admin_topup_agent_stock_allocated','agency_members',p_member_id,
 jsonb_build_object('agency_id',v_member.agency_id,'coins',p_coins,'new_stock',v_new_balance,'daily_used',v_used,'daily_limit',v_daily));
 return jsonb_build_object('success',true,'member_id',p_member_id,'allocated_coins',p_coins,
 'topup_balance_coins',v_new_balance,'daily_used',v_used,'daily_limit',v_daily);
end $$;

revoke all on function public.get_my_authorized_topup_agents() from public,anon;
grant execute on function public.get_my_authorized_topup_agents() to authenticated;
revoke all on function public.admin_allocate_topup_agent_coins(uuid,bigint) from public,anon;
grant execute on function public.admin_allocate_topup_agent_coins(uuid,bigint) to authenticated;
