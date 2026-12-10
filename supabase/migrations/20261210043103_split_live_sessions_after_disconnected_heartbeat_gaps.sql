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
  rules_start_month date;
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
  rules_start_month:=case
    when grace_end is null then null
    when grace_end::date=date_trunc('month',grace_end)::date then date_trunc('month',grace_end)::date
    else (date_trunc('month',grace_end)+interval '1 month')::date
  end;
  select coalesce(diamonds,0) into balance from public.wallets where user_id=uid;
  balance:=coalesce(balance,0);

  with sessions as (
    select (ls.started_at at time zone 'UTC')::date live_day,ls.started_at,
      greatest(0,extract(epoch from (
        (case when ls.ended_at is not null then ls.ended_at
        when lr.is_live and (ls.last_heartbeat_at is null or ls.last_heartbeat_at>=now()-interval '45 seconds') then now()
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
        when lr.is_live and (ls.last_heartbeat_at is null or ls.last_heartbeat_at>=now()-interval '45 seconds') then now()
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
    'grace_period_ends_at',grace_end,'rules_start_month',rules_start_month,'grace_period_active',grace_end is not null and m_start<rules_start_month,
    'rules_enforced',s.earning_rules_enabled and rules_start_month is not null and m_start>=rules_start_month,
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
 rules_start_month date;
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
   rules_start_month:=case
     when grace_end::date=date_trunc('month',grace_end)::date then date_trunc('month',grace_end)::date
     else (date_trunc('month',grace_end)+interval '1 month')::date
   end;

   select coalesce(sum(l.streamer_diamonds),0)::bigint into actual_diamonds
   from public.zoonl_earning_ledger l
   where l.user_id=h.user_id and l.source_date>=m_start and l.source_date<m_end
     and l.event_type in ('gift_earning','gift_earning_legacy','earning_adjustment');

   select coalesce(sum(greatest(0,extract(epoch from (x.session_end-x.started_at))/60.0)),0)::integer
   into live_minute_count
   from (
     select ls.started_at,
       case when ls.ended_at is not null then ls.ended_at
         when lr.is_live and (ls.last_heartbeat_at is null or ls.last_heartbeat_at>=now()-interval '45 seconds') then now()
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
           when lr.is_live and (ls.last_heartbeat_at is null or ls.last_heartbeat_at>=now()-interval '45 seconds') then now()
           when ls.last_heartbeat_at is not null then ls.last_heartbeat_at
           else ls.started_at end as session_end
       from public.room_live_sessions ls join public.live_rooms lr on lr.id=ls.room_id
       where lr.owner_id=h.user_id and ls.started_at>=greatest(m_start::timestamptz,grace_end)
         and ls.started_at<m_end::timestamptz
     ) x
     where x.session_end-x.started_at>=make_interval(mins=>s.minimum_continuous_live_minutes)
   ) valid_days;

   if actual_diamonds<s.basic_salary_target_diamonds
      or (s.earning_rules_enabled and rules_start_month<=m_start and valid_day_count<s.valid_days_required) then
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
CREATE OR REPLACE FUNCTION public.zoonl_live_session_heartbeat(p_room_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare
 v_owner uuid:=auth.uid();
 v_room public.live_rooms%rowtype;
 v_session public.room_live_sessions%rowtype;
begin
 if v_owner is null then raise exception 'LOGIN_REQUIRED'; end if;
 select * into v_room from public.live_rooms where id=p_room_id and owner_id=v_owner and is_live=true;
 if not found then return false; end if;

 select * into v_session from public.room_live_sessions
 where room_id=p_room_id and ended_at is null
 order by started_at desc limit 1 for update;

 if not found then
   insert into public.room_live_sessions(
     room_id,stream_type,session_status,started_at,last_heartbeat_at,stream_provider,stream_channel_id
   ) values(
     p_room_id,
     case when lower(coalesce(v_room.room_type,'video'))='audio' then 'audio' else 'video' end,
     'live',now(),now(),'livekit',p_room_id::text
   );
   return true;
 end if;

 if v_session.last_heartbeat_at is not null and v_session.last_heartbeat_at<now()-interval '45 seconds' then
   update public.room_live_sessions
   set session_status='ended',ended_at=v_session.last_heartbeat_at
   where id=v_session.id;
   insert into public.room_live_sessions(
     room_id,stream_type,session_status,started_at,last_heartbeat_at,stream_provider,stream_channel_id
   ) values(
     p_room_id,v_session.stream_type,'live',now(),now(),
     coalesce(v_session.stream_provider,'livekit'),coalesce(v_session.stream_channel_id,p_room_id::text)
   );
 else
   update public.room_live_sessions set last_heartbeat_at=now() where id=v_session.id;
 end if;
 return true;
end;
$function$
;
revoke all on function public.zoonl_live_session_heartbeat(uuid) from public,anon;
grant execute on function public.zoonl_live_session_heartbeat(uuid) to authenticated;
revoke all on function public.get_my_earning_dashboard(date) from public,anon;
grant execute on function public.get_my_earning_dashboard(date) to authenticated;
revoke all on function public.process_zoonl_monthly_basic_salary(date) from public,anon;
grant execute on function public.process_zoonl_monthly_basic_salary(date) to authenticated;
