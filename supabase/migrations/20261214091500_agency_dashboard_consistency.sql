create or replace function public.get_my_agency_dashboard()
returns jsonb
language plpgsql
security definer
set search_path = 'pg_catalog','public','auth'
as $function$
declare
  v_uid uuid := auth.uid();
  v_rate numeric(18,2);
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  select coins_per_usd into v_rate from public.zoonl_earning_settings where id = 1;
  return jsonb_build_object(
    'coins_per_usd', v_rate,
    'agencies', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', a.id, 'agency_name', a.agency_name, 'agency_code', a.agency_code,
        'agency_status', a.agency_status, 'agency_type', a.agency_type,
        'commission_percent', a.commission_percent, 'created_at', a.created_at,
        'agency_zoonl_id', owner_public.zoonl_id, 'contact_details', a.contact_details,
        'country', a.country, 'official_topup_number', a.official_topup_number,
        'official_whatsapp_number', a.official_whatsapp_number,
        'is_topup_agent', coalesce(my_member.is_topup_agent, false),
        'official_topup_id', my_member.official_topup_id,
        'topup_balance_coins', coalesce(my_member.topup_balance_coins, 0),
        'topup_member_id', my_member.id,
        'member_count', (select count(*) from public.agency_members am
          where am.agency_id = a.id and am.member_status = 'active'
            and coalesce(am.is_topup_agent, false) = false),
        'active_topup_agents', (select count(*) from public.agency_members am
          where am.agency_id = a.id and am.member_status = 'active' and am.is_topup_agent = true),
        'topup_stock_coins', (select coalesce(sum(am.topup_balance_coins), 0)
          from public.agency_members am where am.agency_id = a.id
            and am.member_status = 'active' and am.is_topup_agent = true),
        'earnings_by_currency', case when a.owner_id = v_uid then coalesce((
          select jsonb_object_agg(currency, jsonb_build_object(
            'gross_earnings', gross_earnings, 'agency_commission', agency_commission,
            'host_earnings', host_earnings))
          from (select l.currency, sum(l.gross_diamonds) gross_earnings,
              sum(l.agency_commission_diamonds) agency_commission,
              sum(l.streamer_diamonds) host_earnings
            from public.zoonl_earning_ledger l where l.agency_id = a.id
              and l.event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment')
            group by l.currency) currency_totals
        ), '{}'::jsonb) else '{}'::jsonb end
      ) order by a.created_at desc)
      from public.agencies a
      left join public.user_public_profiles owner_public on owner_public.user_id = a.owner_id
      left join public.agency_members my_member on my_member.agency_id = a.id and my_member.user_id = v_uid
      where a.owner_id = v_uid or (
        a.agency_status = 'approved' and my_member.user_id = v_uid
        and my_member.is_topup_agent = true and my_member.member_status = 'active')
    ), '[]'::jsonb),
    'members', coalesce((
      select jsonb_agg(jsonb_build_object(
        'agency_id', a.id, 'agency_name', a.agency_name, 'user_id', am.user_id,
        'display_name', coalesce(upp.display_name, p.display_name, p.username, 'ZOONL Host'),
        'avatar_url', coalesce(upp.avatar_url, p.avatar_url),
        'country', coalesce(upp.country, p.country), 'zoonl_id', upp.zoonl_id,
        'member_role', am.member_role, 'member_status', am.member_status,
        'joined_at', am.joined_at, 'is_topup_agent', false, 'member_id', am.id
      ) order by am.joined_at desc)
      from public.agency_members am
      join public.agencies a on a.id = am.agency_id and a.owner_id = v_uid
      left join public.profiles p on p.id = am.user_id
      left join public.user_public_profiles upp on upp.user_id = am.user_id
      where am.member_status in ('active','pending')
        and coalesce(am.is_topup_agent, false) = false
    ), '[]'::jsonb)
  );
end;
$function$;

create or replace function public.get_owner_agency_directory()
returns jsonb
language plpgsql
security definer
set search_path = 'pg_catalog','public','auth'
as $function$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not (public.is_zoonl_owner() or public.is_zoonl_admin_allowed('manage_agencies')) then
    raise exception 'PERMISSION_DENIED';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'agency_id', a.id, 'agency_name', a.agency_name, 'agency_code', a.agency_code,
      'agency_status', a.agency_status, 'agency_type', a.agency_type,
      'commission_percent', a.commission_percent, 'owner_id', a.owner_id,
      'country', a.country, 'created_at', a.created_at,
      'active_hosts', (select count(*) from public.agency_members am
        where am.agency_id = a.id and am.member_status = 'active'
          and coalesce(am.is_topup_agent, false) = false),
      'active_topup_agents', (select count(*) from public.agency_members am
        where am.agency_id = a.id and am.member_status = 'active' and am.is_topup_agent = true),
      'topup_stock_coins', (select coalesce(sum(am.topup_balance_coins), 0)
        from public.agency_members am where am.agency_id = a.id
          and am.member_status = 'active' and am.is_topup_agent = true),
      'earnings_by_currency', coalesce((
        select jsonb_object_agg(currency, jsonb_build_object(
          'gross_earnings', gross_earnings, 'agency_commission', agency_commission,
          'host_earnings', host_earnings))
        from (select l.currency, sum(l.gross_diamonds) gross_earnings,
            sum(l.agency_commission_diamonds) agency_commission,
            sum(l.streamer_diamonds) host_earnings
          from public.zoonl_earning_ledger l where l.agency_id = a.id
            and l.event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment')
          group by l.currency) currency_totals
      ), '{}'::jsonb)
    ) order by a.created_at desc)
    from public.agencies a
  ), '[]'::jsonb);
end;
$function$;