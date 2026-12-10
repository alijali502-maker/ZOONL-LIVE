CREATE OR REPLACE FUNCTION public.get_my_agency_earning_report(p_agency_id uuid, p_month_start date DEFAULT (date_trunc('month'::text, now()))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare
  uid uuid:=auth.uid();
  m_start date:=date_trunc('month',coalesce(p_month_start,current_date)::timestamp)::date;
  m_end date;
  ag public.agencies%rowtype;
  hosts jsonb;
  totals jsonb;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into ag from public.agencies where id=p_agency_id;
  if not found then raise exception 'AGENCY_NOT_FOUND'; end if;
  if ag.owner_id<>uid and not public.is_zoonl_owner() and not public.is_zoonl_admin_allowed('manage_agencies') then
    raise exception 'PERMISSION_DENIED';
  end if;
  m_end:=(m_start+interval '1 month')::date;
  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id',am.user_id,'display_name',coalesce(p.display_name,p.username,'ZOONL Host'),
    'zoonl_id',upp.zoonl_id,'member_status',am.member_status,'joined_at',am.joined_at,
    'daily_diamonds',coalesce((select sum(l.streamer_diamonds) from public.zoonl_earning_ledger l
      where l.user_id=am.user_id and l.agency_id=p_agency_id and l.event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment')
        and l.source_date=(now() at time zone 'UTC')::date),0),
    'monthly_gross_diamonds',coalesce((select sum(l.gross_diamonds) from public.zoonl_earning_ledger l
      where l.user_id=am.user_id and l.agency_id=p_agency_id
        and l.event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','earning_adjustment')
        and l.created_at>=m_start::timestamptz and l.created_at<m_end::timestamptz),0),
    'monthly_agency_commission_diamonds',coalesce((select sum(l.agency_commission_diamonds) from public.zoonl_earning_ledger l
      where l.user_id=am.user_id and l.agency_id=p_agency_id
        and l.event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','earning_adjustment')
        and l.created_at>=m_start::timestamptz and l.created_at<m_end::timestamptz),0),
    'monthly_host_earning_diamonds',coalesce((select sum(l.streamer_diamonds) from public.zoonl_earning_ledger l
      where l.user_id=am.user_id and l.agency_id=p_agency_id
        and l.event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','earning_adjustment')
        and l.created_at>=m_start::timestamptz and l.created_at<m_end::timestamptz),0),
    'daily_records',coalesce((
      select jsonb_agg(jsonb_build_object(
        'date',d.source_date,'gross_diamonds',d.gross_amount,
        'agency_commission_diamonds',d.commission_amount,'host_earning_diamonds',d.host_amount
      ) order by d.source_date desc)
      from (
        select l.source_date,sum(l.gross_diamonds)::bigint gross_amount,
          sum(l.agency_commission_diamonds)::bigint commission_amount,
          sum(l.streamer_diamonds)::bigint host_amount
        from public.zoonl_earning_ledger l
        where l.user_id=am.user_id and l.agency_id=p_agency_id
          and l.event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','earning_adjustment')
          and l.source_date>=m_start and l.source_date<m_end
        group by l.source_date
      ) d
    ),'[]'::jsonb)
  ) order by am.joined_at desc),'[]'::jsonb)
  into hosts
  from public.agency_members am
  left join public.profiles p on p.id=am.user_id
  left join public.user_public_profiles upp on upp.user_id=am.user_id
  where am.agency_id=p_agency_id and am.member_status in ('active','pending');

  select jsonb_build_object('gross_diamonds',coalesce(sum(gross_diamonds),0),
    'agency_commission_diamonds',coalesce(sum(agency_commission_diamonds),0),
    'host_earning_diamonds',coalesce(sum(streamer_diamonds),0))
  into totals from public.zoonl_earning_ledger
  where agency_id=p_agency_id and event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment')
    and created_at>=m_start::timestamptz and created_at<m_end::timestamptz;

  return jsonb_build_object('agency_id',ag.id,'agency_name',ag.agency_name,
    'agency_code',ag.agency_code,'agency_status',ag.agency_status,
    'commission_percent',ag.commission_percent,'month_start',m_start,'month_end',m_end,
    'totals',totals,'hosts',hosts);
end;
$function$
;
revoke all on function public.get_my_agency_earning_report(uuid,date) from public,anon;
grant execute on function public.get_my_agency_earning_report(uuid,date) to authenticated;
