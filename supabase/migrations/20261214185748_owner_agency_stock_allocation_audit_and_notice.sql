create or replace function public.owner_allocate_topup_agent_coins(p_member_id uuid,p_coins bigint)
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public,auth
as $function$
declare
  v_member public.agency_members%rowtype;
  v_new_balance bigint;
begin
  if auth.uid() is null or not public.is_zoonl_owner() then
    raise exception 'OWNER_ONLY';
  end if;
  if p_coins is null or p_coins <= 0 then
    raise exception 'INVALID_TOPUP_STOCK_AMOUNT';
  end if;

  select am.* into v_member
  from public.agency_members am
  join public.agencies a on a.id=am.agency_id
  where am.id=p_member_id
    and am.is_topup_agent=true
    and am.member_status='active'
    and a.agency_status='approved'
    and a.agency_type in ('topup','both')
  for update of am;
  if not found then raise exception 'TOPUP_AGENT_NOT_FOUND'; end if;

  if coalesce(v_member.topup_balance_coins,0)::numeric + p_coins::numeric > 9223372036854775807::numeric then
    raise exception 'TOPUP_STOCK_OVERFLOW';
  end if;

  update public.agency_members
  set topup_balance_coins=coalesce(topup_balance_coins,0)+p_coins
  where id=p_member_id
  returning topup_balance_coins into v_new_balance;

  insert into public.user_notifications(user_id,title,body,notification_type)
  values(
    v_member.user_id,
    'Official Top-up Stock Allocated',
    'The Owner allocated '||p_coins::text||
      ' Coins to your agency top-up stock. Available stock: '||v_new_balance::text||' Coins.',
    'topup_agent_stock'
  );

  insert into public.admin_audit_logs(admin_id,action_type,target_table,target_id,action_details)
  values(
    auth.uid(),
    'owner_topup_agent_stock_allocated',
    'agency_members',
    p_member_id,
    jsonb_build_object(
      'agency_id',v_member.agency_id,
      'official_topup_id',v_member.official_topup_id,
      'coins',p_coins,
      'new_stock',v_new_balance
    )
  );

  return jsonb_build_object(
    'success',true,
    'member_id',p_member_id,
    'official_topup_id',v_member.official_topup_id,
    'allocated_coins',p_coins,
    'topup_balance_coins',v_new_balance
  );
end;
$function$;

revoke all on function public.owner_allocate_topup_agent_coins(uuid,bigint) from public,anon;
grant execute on function public.owner_allocate_topup_agent_coins(uuid,bigint) to authenticated;
