create table if not exists public.zoonl_basic_salary_settlements (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete restrict,
 month_start date not null,month_end date not null,
 actual_earning_diamonds bigint not null default 0,valid_days integer not null default 0,
 live_minutes integer not null default 0,salary_amount numeric(18,2) not null check(salary_amount>0),
 salary_currency text not null,status text not null default 'paid' check(status in ('paid','reversed')),
 earning_ledger_id uuid references public.zoonl_earning_ledger(id),
 paid_at timestamptz not null default now(),created_at timestamptz not null default now(),
 unique(user_id,month_start)
);
alter table public.zoonl_basic_salary_settlements enable row level security;
revoke all on public.zoonl_basic_salary_settlements from anon,authenticated;
CREATE OR REPLACE FUNCTION public.process_zoonl_monthly_basic_salary(p_month_start date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare
 s public.zoonl_earning_settings%rowtype;
 h record;
 m_start date:=date_trunc('month',coalesce(p_month_start,current_date)::timestamp)::date;
 m_end date;
 reg_at timestamptz;
 grace_end timestamptz;
 actual_diamonds bigint;
 valid_day_count integer;
 live_minute_count integer;
 rate_exists boolean;
 settlement_id uuid;
 ledger_id uuid;
 currency_balance numeric(18,2);
 processed integer:=0;
 skipped integer:=0;
begin
 if auth.uid() is not null and not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 m_end:=(m_start+interval '1 month')::date;
 if m_end>date_trunc('month',now())::date then raise exception 'MONTH_NOT_COMPLETE'; end if;
 select * into s from public.zoonl_earning_settings where id=1;
 if s.basic_salary_amount<=0 then
   return jsonb_build_object('success',true,'processed',0,'skipped',0,'reason','BASIC_SALARY_AMOUNT_NOT_CONFIGURED');
 end if;
 select exists(select 1 from public.zoonl_payout_currency_rates where currency_code=upper(s.basic_salary_currency) and enabled=true)
 into rate_exists;
 if not rate_exists then raise exception 'BASIC_SALARY_CURRENCY_NOT_ENABLED'; end if;

 for h in
   select distinct a.user_id
   from public.host_applications a
   join public.host_verification_submissions v on v.user_id=a.user_id
   where a.application_status='approved' and v.verification_status='approved'
     and v.date_of_birth<=(current_date-interval '18 years')::date
 loop
   select min(created_at) into reg_at from public.host_applications
   where user_id=h.user_id and application_status='approved';
   grace_end:=reg_at+make_interval(months=>s.grace_period_months);

   select coalesce(sum(l.streamer_diamonds),0)::bigint into actual_diamonds
   from public.zoonl_earning_ledger l
   where l.user_id=h.user_id and l.source_date>=m_start and l.source_date<m_end
     and l.event_type in ('gift_earning','gift_earning_legacy','earning_adjustment');

   select coalesce(sum(greatest(0,extract(epoch from (x.session_end-x.started_at))/60.0)),0)::integer
   into live_minute_count
   from (
     select ls.started_at,
       case when ls.ended_at is not null then ls.ended_at
         when lr.is_live and (ls.last_heartbeat_at is null or ls.last_heartbeat_at>=now()-interval '90 seconds') then now()
         when ls.last_heartbeat_at is not null then ls.last_heartbeat_at
         else ls.started_at end as session_end
     from public.room_live_sessions ls join public.live_rooms lr on lr.id=ls.room_id
     where lr.owner_id=h.user_id and ls.started_at>=m_start::timestamptz and ls.started_at<m_end::timestamptz
   ) x;

   select count(*) into valid_day_count
   from (
     select distinct (x.started_at at time zone 'UTC')::date live_day
     from (
       select ls.started_at,
         case when ls.ended_at is not null then ls.ended_at
           when lr.is_live and (ls.last_heartbeat_at is null or ls.last_heartbeat_at>=now()-interval '90 seconds') then now()
           when ls.last_heartbeat_at is not null then ls.last_heartbeat_at
           else ls.started_at end as session_end
       from public.room_live_sessions ls join public.live_rooms lr on lr.id=ls.room_id
       where lr.owner_id=h.user_id and ls.started_at>=greatest(m_start::timestamptz,grace_end)
         and ls.started_at<m_end::timestamptz
     ) x
     where x.session_end-x.started_at>=make_interval(mins=>s.minimum_continuous_live_minutes)
   ) valid_days;

   if actual_diamonds<s.basic_salary_target_diamonds
      or (s.earning_rules_enabled and grace_end<=m_end::timestamptz and valid_day_count<s.valid_days_required) then
     skipped:=skipped+1;
     continue;
   end if;

   insert into public.zoonl_basic_salary_settlements(
     user_id,month_start,month_end,actual_earning_diamonds,valid_days,live_minutes,
     salary_amount,salary_currency,status
   ) values(
     h.user_id,m_start,m_end,actual_diamonds,valid_day_count,live_minute_count,
     s.basic_salary_amount,upper(s.basic_salary_currency),'paid'
   ) on conflict(user_id,month_start) do nothing returning id into settlement_id;
   if settlement_id is null then
     skipped:=skipped+1;
     continue;
   end if;

   insert into public.zoonl_currency_wallets(user_id,currency_code,balance)
   values(h.user_id,upper(s.basic_salary_currency),s.basic_salary_amount)
   on conflict(user_id,currency_code) do update
     set balance=public.zoonl_currency_wallets.balance+excluded.balance,updated_at=now();
   select cw.balance into currency_balance from public.zoonl_currency_wallets cw
   where cw.user_id=h.user_id and cw.currency_code=upper(s.basic_salary_currency);

   insert into public.zoonl_currency_wallet_transactions(
     user_id,currency_code,transaction_type,amount,balance_after,reference_id,description
   ) values(
     h.user_id,upper(s.basic_salary_currency),'basic_salary_credit',
     s.basic_salary_amount,currency_balance,settlement_id,
     'ZOONL LIVE monthly Basic Salary for '||m_start::text
   );

   insert into public.zoonl_earning_ledger(
     user_id,event_type,source_date,currency,gross_diamonds,agency_commission_diamonds,
     streamer_diamonds,platform_retained_diamonds,metadata,created_at
   ) values(
     h.user_id,'basic_salary',m_end-1,upper(s.basic_salary_currency),0,0,0,0,
     jsonb_build_object('salary_amount',s.basic_salary_amount,'salary_currency',upper(s.basic_salary_currency),
       'month_start',m_start,'actual_earning_diamonds',actual_diamonds,
       'valid_days',valid_day_count,'live_minutes',live_minute_count,'settlement_id',settlement_id),
     (m_end::timestamptz-interval '1 second')
   ) returning id into ledger_id;

   update public.zoonl_basic_salary_settlements set earning_ledger_id=ledger_id where id=settlement_id;

   insert into public.streamer_earnings(
     streamer_id,source_type,gross_amount,agency_commission,streamer_amount,currency,reference_id,created_at
   ) values(
     h.user_id,'basic_salary',s.basic_salary_amount,0,s.basic_salary_amount,
     upper(s.basic_salary_currency),settlement_id,(m_end::timestamptz-interval '1 second')
   );

   insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
   values(h.user_id,'Monthly Basic Salary Paid',
     s.basic_salary_amount::text||' '||upper(s.basic_salary_currency)||' Basic Salary was credited for '||m_start::text||'.',
     'basic_salary',settlement_id,false);
   processed:=processed+1;
 end loop;

 return jsonb_build_object('success',true,'month_start',m_start,'processed',processed,'skipped',skipped,
   'salary_amount',s.basic_salary_amount,'salary_currency',upper(s.basic_salary_currency));
end;
$function$
;
CREATE OR REPLACE FUNCTION public.get_my_earning_dashboard(p_month_start date DEFAULT (date_trunc('month'::text, now()))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare
  uid uuid:=auth.uid();
  m_start date:=date_trunc('month',coalesce(p_month_start,current_date)::timestamp)::date;
  m_end date;
  s public.zoonl_earning_settings%rowtype;
  grace_end timestamptz;
  live_minutes numeric:=0;
  valid_days integer:=0;
  balance bigint:=0;
  earning_rows jsonb:='[]'::jsonb;
  daily_rows jsonb:='[]'::jsonb;
  live_rows jsonb:='[]'::jsonb;
  salary_paid numeric(18,2):=0;
  salary_paid_currency text;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  m_end:=(m_start+interval '1 month')::date;
  select * into s from public.zoonl_earning_settings where id=1;
  select min(created_at)+make_interval(months=>s.grace_period_months)
    into grace_end from public.host_applications
    where user_id=uid and application_status='approved';
  select coalesce(diamonds,0) into balance from public.wallets where user_id=uid;
  balance:=coalesce(balance,0);

  with sessions as (
    select (ls.started_at at time zone 'UTC')::date live_day,ls.started_at,
      greatest(0,extract(epoch from (
        (case when ls.ended_at is not null then ls.ended_at
        when lr.is_live and (ls.last_heartbeat_at is null or ls.last_heartbeat_at>=now()-interval '90 seconds') then now()
        when ls.last_heartbeat_at is not null then ls.last_heartbeat_at
        else ls.started_at end)-ls.started_at
      ))/60.0) duration_minutes
    from public.room_live_sessions ls join public.live_rooms lr on lr.id=ls.room_id
    where lr.owner_id=uid and ls.started_at>=m_start::timestamptz and ls.started_at<m_end::timestamptz
  )
  select coalesce(sum(duration_minutes),0),
    count(distinct live_day) filter(where duration_minutes>=s.minimum_continuous_live_minutes and (grace_end is null or started_at>=grace_end))
  into live_minutes,valid_days from sessions;

  with sessions as (
    select (ls.started_at at time zone 'UTC')::date live_day,
      greatest(0,extract(epoch from (
        (case when ls.ended_at is not null then ls.ended_at
        when lr.is_live and (ls.last_heartbeat_at is null or ls.last_heartbeat_at>=now()-interval '90 seconds') then now()
        when ls.last_heartbeat_at is not null then ls.last_heartbeat_at
        else ls.started_at end)-ls.started_at
      ))/60.0) duration_minutes
    from public.room_live_sessions ls join public.live_rooms lr on lr.id=ls.room_id
    where lr.owner_id=uid and ls.started_at>=m_start::timestamptz and ls.started_at<m_end::timestamptz
  ), by_day as (
    select live_day,round(sum(duration_minutes))::integer total_minutes,
      round(max(duration_minutes))::integer longest_minutes,
      max(duration_minutes)>=s.minimum_continuous_live_minutes valid_day
    from sessions group by live_day
  )
  select coalesce(jsonb_agg(jsonb_build_object('date',live_day,'total_minutes',total_minutes,
    'longest_continuous_minutes',longest_minutes,'valid_day',valid_day) order by live_day),'[]'::jsonb)
  into live_rows from by_day;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',l.id,'event_type',l.event_type,'gross_diamonds',l.gross_diamonds,
    'agency_commission_diamonds',l.agency_commission_diamonds,'streamer_diamonds',l.streamer_diamonds,
    'currency',l.currency,'created_at',l.created_at,'source_date',l.source_date,'metadata',l.metadata
  ) order by l.created_at desc),'[]'::jsonb)
  into earning_rows from public.zoonl_earning_ledger l
  where l.user_id=uid and l.created_at>=m_start::timestamptz and l.created_at<m_end::timestamptz;

  select coalesce(jsonb_agg(jsonb_build_object('date',d,'gift_diamonds',gift_amount,
    'bonus_diamonds',bonus_amount,'total_diamonds',gift_amount+bonus_amount) order by d desc),'[]'::jsonb)
  into daily_rows from (
    select source_date d,
      coalesce(sum(streamer_diamonds) filter(where event_type in ('gift_earning','gift_earning_legacy')),0)::bigint gift_amount,
      coalesce(sum(streamer_diamonds) filter(where event_type='daily_sending_bonus'),0)::bigint bonus_amount
    from public.zoonl_earning_ledger
    where user_id=uid and source_date>=m_start and source_date<m_end group by source_date
  ) x;

  select coalesce(sum(salary_amount),0),coalesce(max(salary_currency),s.basic_salary_currency)
    into salary_paid,salary_paid_currency
  from public.zoonl_basic_salary_settlements
  where user_id=uid and month_start=m_start and status='paid';

  return jsonb_build_object(
    'month_start',m_start,'month_end',m_end,'diamonds_balance',balance,
    'actual_earning_diamonds',coalesce((select sum(streamer_diamonds) from public.zoonl_earning_ledger where user_id=uid and event_type in ('gift_earning','gift_earning_legacy') and created_at>=m_start::timestamptz and created_at<m_end::timestamptz),0),
    'gift_earning_diamonds',coalesce((select sum(streamer_diamonds) from public.zoonl_earning_ledger where user_id=uid and event_type in ('gift_earning','gift_earning_legacy') and created_at>=m_start::timestamptz and created_at<m_end::timestamptz),0),
    'bonus_diamonds',coalesce((select sum(streamer_diamonds) from public.zoonl_earning_ledger where user_id=uid and event_type='daily_sending_bonus' and created_at>=m_start::timestamptz and created_at<m_end::timestamptz),0),
    'live_duration_minutes',round(live_minutes)::integer,'valid_days',valid_days,
    'grace_period_ends_at',grace_end,'grace_period_active',grace_end is not null and now()<grace_end,
    'rules_enforced',s.earning_rules_enabled and grace_end is not null and now()>=grace_end,
    'cashout_minimum_usd',s.cashout_minimum_usd,
    'minimum_cashout_diamonds',ceil(s.cashout_minimum_usd*s.diamonds_per_usd)::bigint,
    'diamonds_per_usd',s.diamonds_per_usd,'direct_host_share_percent',s.direct_host_share_percent,
    'valid_days_required',s.valid_days_required,'minimum_continuous_live_minutes',s.minimum_continuous_live_minutes,
    'basic_salary_target_diamonds',s.basic_salary_target_diamonds,'basic_salary_amount',s.basic_salary_amount,
    'basic_salary_currency',s.basic_salary_currency,'basic_salary_paid',salary_paid,
    'basic_salary_paid_currency',salary_paid_currency,'earnings',earning_rows,'daily_earnings',daily_rows,'daily_live',live_rows
  );
end;
$function$
;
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
    sum(l.streamer_diamonds)::bigint host_earning_diamonds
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
   'host_earning_diamonds',host_earning_diamonds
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
 return jsonb_build_object('month_start',m_start,'month_end',m_end,'totals',totals,'branches',agencies,'hosts',hosts,'salary_payments',salary_payments);
end;
$function$
;
revoke all on function public.process_zoonl_monthly_basic_salary(date) from public,anon;
grant execute on function public.process_zoonl_monthly_basic_salary(date) to authenticated;
revoke all on function public.get_my_earning_dashboard(date) from public,anon;
grant execute on function public.get_my_earning_dashboard(date) to authenticated;
revoke all on function public.get_owner_zoonl_earning_report(date) from public,anon;
grant execute on function public.get_owner_zoonl_earning_report(date) to authenticated;
do $$
begin
 if not exists(select 1 from cron.job where jobname='zoonl-monthly-basic-salary') then
   perform cron.schedule('zoonl-monthly-basic-salary','0 2 1 * *',
     'select public.process_zoonl_monthly_basic_salary((date_trunc(''month'', now()) - interval ''1 month'')::date);');
 end if;
end $$;
