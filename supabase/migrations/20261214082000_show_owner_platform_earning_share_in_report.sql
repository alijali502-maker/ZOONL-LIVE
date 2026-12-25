-- Adds exact Owner / Platform share totals to the private Owner monthly report.

CREATE OR REPLACE FUNCTION public.get_owner_zoonl_earning_report(p_month_start date DEFAULT (date_trunc('month'::text, now()))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare
  uid uuid:=auth.uid();
  m_start date:=date_trunc('month',coalesce(p_month_start,current_date)::timestamp)::date;
  m_end date;
  totals jsonb;
  agencies jsonb;
  hosts jsonb;
  salary_payments jsonb;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  m_end:=(m_start+interval '1 month')::date;

  select jsonb_build_object(
    'gross_diamonds',coalesce(sum(gross_diamonds),0),
    'agency_commission_diamonds',coalesce(sum(agency_commission_diamonds),0),
    'host_earning_diamonds',coalesce(sum(streamer_diamonds),0),
    'platform_retained_diamonds',coalesce(sum(platform_retained_diamonds),0),
    'gross_usd',coalesce(sum(coalesce(nullif(metadata->>'gross_usd','')::numeric,0)),0),
    'agency_commission_usd',coalesce(sum(coalesce(nullif(metadata->>'agency_commission_usd','')::numeric,0)),0),
    'host_earning_usd',coalesce(sum(coalesce(nullif(metadata->>'streamer_usd','')::numeric,0)),0),
    'platform_retained_usd',coalesce(sum(coalesce(nullif(metadata->>'platform_retained_usd','')::numeric,0)),0),
    'host_count',count(distinct user_id)
  ) into totals
  from public.zoonl_earning_ledger
  where created_at>=m_start::timestamptz and created_at<m_end::timestamptz
    and event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment');

  with grouped as (
    select l.agency_id,coalesce(a.agency_name,'Main Branch') branch_name,
      coalesce(a.agency_code,'DIRECT') branch_code,
      count(distinct l.user_id) host_count,
      sum(l.gross_diamonds)::bigint gross_diamonds,
      sum(l.agency_commission_diamonds)::bigint agency_commission_diamonds,
      sum(l.streamer_diamonds)::bigint host_earning_diamonds,
      sum(l.platform_retained_diamonds)::bigint platform_retained_diamonds
    from public.zoonl_earning_ledger l
    left join public.agencies a on a.id=l.agency_id
    where l.created_at>=m_start::timestamptz and l.created_at<m_end::timestamptz
      and l.event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment')
    group by l.agency_id,a.agency_name,a.agency_code
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'agency_id',agency_id,'branch_name',branch_name,'branch_code',branch_code,
    'host_count',host_count,'gross_diamonds',gross_diamonds,
    'agency_commission_diamonds',agency_commission_diamonds,
    'host_earning_diamonds',host_earning_diamonds,
    'platform_retained_diamonds',platform_retained_diamonds
  ) order by gross_diamonds desc),'[]'::jsonb)
  into agencies from grouped;

  with grouped as (
    select l.user_id,l.agency_id,
      sum(l.gross_diamonds)::bigint gross_diamonds,
      sum(l.agency_commission_diamonds)::bigint commission_diamonds,
      sum(l.streamer_diamonds)::bigint host_diamonds
    from public.zoonl_earning_ledger l
    where l.created_at>=m_start::timestamptz and l.created_at<m_end::timestamptz
      and l.event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment')
    group by l.user_id,l.agency_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id',g.user_id,
    'display_name',coalesce(p.display_name,p.username,'ZOONL Host'),
    'zoonl_id',upp.zoonl_id,
    'agency_id',g.agency_id,
    'agency_name',coalesce(a.agency_name,'Main Branch'),
    'agency_code',coalesce(a.agency_code,'DIRECT'),
    'branch_type',case when g.agency_id is null then 'direct' else 'agency' end,
    'daily_diamonds',coalesce((
      select sum(l.streamer_diamonds) from public.zoonl_earning_ledger l
      where l.user_id=g.user_id and l.agency_id is not distinct from g.agency_id
        and l.source_date=(now() at time zone 'UTC')::date
        and l.event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment')
    ),0),
    'monthly_gross_diamonds',g.gross_diamonds,
    'monthly_agency_commission_diamonds',g.commission_diamonds,
    'monthly_host_earning_diamonds',g.host_diamonds,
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
        where l.user_id=g.user_id and l.agency_id is not distinct from g.agency_id
          and l.source_date>=m_start and l.source_date<m_end
          and l.event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment')
        group by l.source_date
      ) d
    ),'[]'::jsonb)
  ) order by g.host_diamonds desc),'[]'::jsonb)
  into hosts
  from grouped g
  left join public.profiles p on p.id=g.user_id
  left join public.user_public_profiles upp on upp.user_id=g.user_id
  left join public.agencies a on a.id=g.agency_id;

  select coalesce(jsonb_agg(jsonb_build_object('currency',salary_currency,'amount',sum_amount) order by salary_currency),'[]'::jsonb)
  into salary_payments
  from (
    select salary_currency,sum(salary_amount)::numeric(18,2) sum_amount
    from public.zoonl_basic_salary_settlements
    where month_start=m_start and status='paid'
    group by salary_currency
  ) x;
  return jsonb_build_object(
    'month_start',m_start,'month_end',m_end,'totals',totals,
    'branches',agencies,'hosts',hosts,'salary_payments',salary_payments
  );
end;
$function$

