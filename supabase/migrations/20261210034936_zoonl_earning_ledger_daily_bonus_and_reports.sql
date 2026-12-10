
create table if not exists public.zoonl_earning_settings (
 id integer primary key default 1 check(id=1),
 earning_rules_enabled boolean not null default true,
 grace_period_months integer not null default 2 check(grace_period_months between 0 and 12),
 valid_days_required integer not null default 15 check(valid_days_required between 0 and 31),
 minimum_continuous_live_minutes integer not null default 60 check(minimum_continuous_live_minutes between 1 and 1440),
 daily_sending_threshold_coins bigint not null default 2000000 check(daily_sending_threshold_coins>0),
 daily_sending_bonus_diamonds bigint not null default 50000 check(daily_sending_bonus_diamonds>=0),
 direct_host_share_percent numeric(5,2) not null default 70 check(direct_host_share_percent between 0 and 100),
 cashout_minimum_usd numeric(12,2) not null default 50 check(cashout_minimum_usd>=0),
 diamonds_per_usd numeric(14,4) not null default 100 check(diamonds_per_usd>0),
 basic_salary_target_diamonds bigint not null default 500000 check(basic_salary_target_diamonds>=0),
 basic_salary_amount numeric(12,2) not null default 0 check(basic_salary_amount>=0),
 basic_salary_currency text not null default 'USD',
 updated_by uuid,
 updated_at timestamptz not null default now()
);
insert into public.zoonl_earning_settings(id) values(1) on conflict(id) do nothing;

create table if not exists public.zoonl_earning_ledger (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete restrict,
 agency_id uuid references public.agencies(id) on delete set null,
 event_type text not null check(event_type in ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment','cashout_debit')),
 source_transaction_id bigint,
 source_date date not null,
 currency text not null default 'DIAMOND',
 gross_diamonds bigint not null default 0 check(gross_diamonds>=0),
 agency_commission_diamonds bigint not null default 0 check(agency_commission_diamonds>=0),
 streamer_diamonds bigint not null default 0 check(streamer_diamonds>=0),
 platform_retained_diamonds bigint not null default 0 check(platform_retained_diamonds>=0),
 metadata jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now()
);
create unique index if not exists zoonl_earning_ledger_source_event_uidx on public.zoonl_earning_ledger(source_transaction_id,event_type) where source_transaction_id is not null;
create unique index if not exists zoonl_earning_ledger_daily_bonus_uidx on public.zoonl_earning_ledger(user_id,source_date,event_type) where event_type='daily_sending_bonus';
create index if not exists zoonl_earning_ledger_user_date_idx on public.zoonl_earning_ledger(user_id,created_at desc);
create index if not exists zoonl_earning_ledger_agency_date_idx on public.zoonl_earning_ledger(agency_id,created_at desc);
alter table public.zoonl_earning_settings enable row level security;
alter table public.zoonl_earning_ledger enable row level security;
revoke all on public.zoonl_earning_settings from anon,authenticated;
revoke all on public.zoonl_earning_ledger from anon,authenticated;

CREATE OR REPLACE FUNCTION public.apply_zoonl_earning_ledger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
declare
  s public.zoonl_earning_settings%rowtype;
  a_id uuid;
  commission_pct numeric:=0;
  gross bigint:=greatest(coalesce(new.creator_remuneration_earned,0),0);
  commission bigint:=0;
  host_amount bigint:=0;
  platform_amount bigint:=0;
  ledger_id uuid;
  bonus_id uuid;
  event_day date:=(new.created_at at time zone 'UTC')::date;
  daily_coins bigint:=0;
begin
  if new.project_name<>'ZOONL LIVE' or new.status<>'ZOONL_LIVE_COMPLETED'
     or new.receiver_id is null or gross<=0 then return new; end if;

  select * into s from public.zoonl_earning_settings where id=1;

  select ag.id,greatest(0,least(100,coalesce(ag.commission_percent,0)))
    into a_id,commission_pct
  from public.agency_members am
  join public.agencies ag on ag.id=am.agency_id
  where am.user_id=new.receiver_id and am.member_status='active'
    and am.joined_at<=new.created_at and ag.agency_status='approved'
  order by am.joined_at desc limit 1;

  if a_id is not null then
    commission:=round(gross*commission_pct/100.0)::bigint;
    host_amount:=greatest(0,gross-commission);
  else
    host_amount:=round(gross*coalesce(s.direct_host_share_percent,70)/100.0)::bigint;
  end if;
  platform_amount:=greatest(0,gross-commission-host_amount);

  insert into public.zoonl_earning_ledger(
    user_id,agency_id,event_type,source_transaction_id,source_date,
    gross_diamonds,agency_commission_diamonds,streamer_diamonds,
    platform_retained_diamonds,metadata,created_at
  ) values(
    new.receiver_id,a_id,'gift_earning',new.id,event_day,gross,commission,
    host_amount,platform_amount,
    jsonb_build_object('gift_code',new.zoonl_gift_code,'gift_name',new.zoonl_gift_name,'coins_spent',new.coins_spent),
    new.created_at
  ) on conflict do nothing returning id into ledger_id;

  if ledger_id is not null then
    insert into public.wallets(user_id) values(new.receiver_id) on conflict(user_id) do nothing;
    update public.wallets set diamonds=diamonds+host_amount,updated_at=now() where user_id=new.receiver_id;
    insert into public.wallet_transactions(user_id,transaction_type,currency,amount,reference_id,description,created_at)
    values(new.receiver_id,'gift_earning','diamonds',host_amount,ledger_id,
      'ZOONL LIVE gift earning: '||coalesce(new.zoonl_gift_name,'Live gift'),new.created_at);
    insert into public.streamer_earnings(streamer_id,agency_id,source_type,gross_amount,agency_commission,streamer_amount,currency,reference_id,created_at)
    values(new.receiver_id,a_id,'gift',gross,commission,host_amount,'DIAMOND',ledger_id,new.created_at);
  end if;

  select coalesce(sum(t.coins_spent),0)::bigint into daily_coins
  from public.zoonl_live_gift_transactions t
  where t.project_name='ZOONL LIVE' and t.status='ZOONL_LIVE_COMPLETED'
    and t.receiver_id=new.receiver_id
    and t.created_at >= (event_day::timestamp at time zone 'UTC')
    and t.created_at < ((event_day+1)::timestamp at time zone 'UTC');

  if daily_coins>=coalesce(s.daily_sending_threshold_coins,2000000)
     and coalesce(s.daily_sending_bonus_diamonds,0)>0 then
    insert into public.zoonl_earning_ledger(
      user_id,agency_id,event_type,source_date,gross_diamonds,
      agency_commission_diamonds,streamer_diamonds,platform_retained_diamonds,metadata
    ) values(
      new.receiver_id,a_id,'daily_sending_bonus',event_day,
      s.daily_sending_bonus_diamonds,0,s.daily_sending_bonus_diamonds,0,
      jsonb_build_object('daily_sending_coins',daily_coins,'threshold_coins',s.daily_sending_threshold_coins)
    ) on conflict do nothing returning id into bonus_id;

    if bonus_id is not null then
      update public.wallets set diamonds=diamonds+s.daily_sending_bonus_diamonds,updated_at=now()
      where user_id=new.receiver_id;
      insert into public.wallet_transactions(user_id,transaction_type,currency,amount,reference_id,description)
      values(new.receiver_id,'daily_sending_bonus','diamonds',s.daily_sending_bonus_diamonds,bonus_id,'ZOONL LIVE daily sending bonus');
      insert into public.streamer_earnings(streamer_id,agency_id,source_type,gross_amount,agency_commission,streamer_amount,currency,reference_id)
      values(new.receiver_id,a_id,'bonus',s.daily_sending_bonus_diamonds,0,s.daily_sending_bonus_diamonds,'DIAMOND',bonus_id);
      insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
      values(new.receiver_id,'Daily Sending Bonus Awarded',
        'You reached the daily sending target and received '||s.daily_sending_bonus_diamonds::text||' Diamonds.',
        'earning_bonus',bonus_id,false);
    end if;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_apply_zoonl_earning_ledger on public.zoonl_live_gift_transactions;
create trigger trg_apply_zoonl_earning_ledger after insert on public.zoonl_live_gift_transactions
for each row execute function public.apply_zoonl_earning_ledger();

with inserted as (
 insert into public.zoonl_earning_ledger(user_id,event_type,source_transaction_id,source_date,gross_diamonds,agency_commission_diamonds,streamer_diamonds,platform_retained_diamonds,metadata,created_at)
 select t.receiver_id,'gift_earning_legacy',t.id,(t.created_at at time zone 'UTC')::date,t.creator_remuneration_earned,0,t.creator_remuneration_earned,0,
  jsonb_build_object('legacy_import',true,'gift_code',t.zoonl_gift_code,'gift_name',t.zoonl_gift_name),t.created_at
 from public.zoonl_live_gift_transactions t where t.project_name='ZOONL LIVE' and t.status='ZOONL_LIVE_COMPLETED' and t.creator_remuneration_earned>0
 on conflict do nothing returning user_id,streamer_diamonds
), totals as (select user_id,sum(streamer_diamonds)::bigint amount from inserted group by user_id),
ensure_wallet as (insert into public.wallets(user_id) select user_id from totals on conflict(user_id) do nothing returning user_id)
update public.wallets w set diamonds=w.diamonds+t.amount,updated_at=now() from totals t where w.user_id=t.user_id;

insert into public.streamer_earnings(streamer_id,source_type,gross_amount,agency_commission,streamer_amount,currency,reference_id,created_at)
select l.user_id,'gift',l.gross_diamonds,0,l.streamer_diamonds,'DIAMOND',l.id,l.created_at
from public.zoonl_earning_ledger l where l.event_type='gift_earning_legacy'
and not exists(select 1 from public.streamer_earnings se where se.reference_id=l.id);

with daily as (
 select t.receiver_id,(t.created_at at time zone 'UTC')::date event_day,sum(t.coins_spent)::bigint coins
 from public.zoonl_live_gift_transactions t where t.project_name='ZOONL LIVE' and t.status='ZOONL_LIVE_COMPLETED'
 group by t.receiver_id,(t.created_at at time zone 'UTC')::date
 having sum(t.coins_spent)>=(select daily_sending_threshold_coins from public.zoonl_earning_settings where id=1)
), inserted as (
 insert into public.zoonl_earning_ledger(user_id,event_type,source_date,gross_diamonds,agency_commission_diamonds,streamer_diamonds,platform_retained_diamonds,metadata)
 select d.receiver_id,'daily_sending_bonus',d.event_day,s.daily_sending_bonus_diamonds,0,s.daily_sending_bonus_diamonds,0,
  jsonb_build_object('legacy_import',true,'daily_sending_coins',d.coins,'threshold_coins',s.daily_sending_threshold_coins)
 from daily d cross join public.zoonl_earning_settings s where s.id=1 and s.daily_sending_bonus_diamonds>0
 on conflict do nothing returning id,user_id,streamer_diamonds
), totals as (select user_id,sum(streamer_diamonds)::bigint amount from inserted group by user_id),
ensure_wallet as (insert into public.wallets(user_id) select user_id from totals on conflict(user_id) do nothing returning user_id)
update public.wallets w set diamonds=w.diamonds+t.amount,updated_at=now() from totals t where w.user_id=t.user_id;

insert into public.streamer_earnings(streamer_id,source_type,gross_amount,agency_commission,streamer_amount,currency,reference_id,created_at)
select l.user_id,'bonus',l.gross_diamonds,0,l.streamer_diamonds,'DIAMOND',l.id,l.created_at
from public.zoonl_earning_ledger l where l.event_type='daily_sending_bonus'
and not exists(select 1 from public.streamer_earnings se where se.reference_id=l.id);

insert into public.wallet_transactions(user_id,transaction_type,currency,amount,reference_id,description,created_at)
select l.user_id,'daily_sending_bonus','diamonds',l.streamer_diamonds,l.id,'ZOONL LIVE historical daily sending bonus',l.created_at
from public.zoonl_earning_ledger l where l.event_type='daily_sending_bonus' and l.metadata->>'legacy_import'='true'
and not exists(select 1 from public.wallet_transactions wt where wt.reference_id=l.id);

CREATE OR REPLACE FUNCTION public.owner_update_zoonl_earning_settings(p_settings jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
declare r public.zoonl_earning_settings%rowtype;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  if p_settings is null or jsonb_typeof(p_settings)<>'object' then raise exception 'INVALID_SETTINGS'; end if;
  update public.zoonl_earning_settings set
    earning_rules_enabled=coalesce((p_settings->>'earning_rules_enabled')::boolean,earning_rules_enabled),
    grace_period_months=coalesce((p_settings->>'grace_period_months')::integer,grace_period_months),
    valid_days_required=coalesce((p_settings->>'valid_days_required')::integer,valid_days_required),
    minimum_continuous_live_minutes=coalesce((p_settings->>'minimum_continuous_live_minutes')::integer,minimum_continuous_live_minutes),
    daily_sending_threshold_coins=coalesce((p_settings->>'daily_sending_threshold_coins')::bigint,daily_sending_threshold_coins),
    daily_sending_bonus_diamonds=coalesce((p_settings->>'daily_sending_bonus_diamonds')::bigint,daily_sending_bonus_diamonds),
    direct_host_share_percent=coalesce((p_settings->>'direct_host_share_percent')::numeric,direct_host_share_percent),
    cashout_minimum_usd=coalesce((p_settings->>'cashout_minimum_usd')::numeric,cashout_minimum_usd),
    diamonds_per_usd=coalesce((p_settings->>'diamonds_per_usd')::numeric,diamonds_per_usd),
    basic_salary_target_diamonds=coalesce((p_settings->>'basic_salary_target_diamonds')::bigint,basic_salary_target_diamonds),
    basic_salary_amount=coalesce((p_settings->>'basic_salary_amount')::numeric,basic_salary_amount),
    basic_salary_currency=coalesce(nullif(upper(trim(p_settings->>'basic_salary_currency')),''),basic_salary_currency),
    updated_by=auth.uid(),updated_at=now()
  where id=1 returning * into r;
  return jsonb_build_object(
    'earning_rules_enabled',r.earning_rules_enabled,'grace_period_months',r.grace_period_months,
    'valid_days_required',r.valid_days_required,'minimum_continuous_live_minutes',r.minimum_continuous_live_minutes,
    'daily_sending_threshold_coins',r.daily_sending_threshold_coins,'daily_sending_bonus_diamonds',r.daily_sending_bonus_diamonds,
    'direct_host_share_percent',r.direct_host_share_percent,'cashout_minimum_usd',r.cashout_minimum_usd,
    'diamonds_per_usd',r.diamonds_per_usd,'basic_salary_target_diamonds',r.basic_salary_target_diamonds,
    'basic_salary_amount',r.basic_salary_amount,'basic_salary_currency',r.basic_salary_currency,'updated_at',r.updated_at
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_earning_dashboard(p_month_start date DEFAULT (date_trunc('month'::text, now()))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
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
        (case when ls.ended_at is not null then ls.ended_at when lr.is_live then now() else ls.started_at end)-ls.started_at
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
        (case when ls.ended_at is not null then ls.ended_at when lr.is_live then now() else ls.started_at end)-ls.started_at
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

  return jsonb_build_object(
    'month_start',m_start,'month_end',m_end,'diamonds_balance',balance,
    'actual_earning_diamonds',coalesce((select sum(streamer_diamonds) from public.zoonl_earning_ledger where user_id=uid and created_at>=m_start::timestamptz and created_at<m_end::timestamptz),0),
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
    'basic_salary_currency',s.basic_salary_currency,'earnings',earning_rows,'daily_earnings',daily_rows,'daily_live',live_rows
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_agency_earning_report(p_agency_id uuid, p_month_start date DEFAULT (date_trunc('month'::text, now()))::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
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
      where l.user_id=am.user_id and l.agency_id=p_agency_id and l.source_date=(now() at time zone 'UTC')::date),0),
    'monthly_gross_diamonds',coalesce((select sum(l.gross_diamonds) from public.zoonl_earning_ledger l
      where l.user_id=am.user_id and l.agency_id=p_agency_id and l.created_at>=m_start::timestamptz and l.created_at<m_end::timestamptz),0),
    'monthly_agency_commission_diamonds',coalesce((select sum(l.agency_commission_diamonds) from public.zoonl_earning_ledger l
      where l.user_id=am.user_id and l.agency_id=p_agency_id and l.created_at>=m_start::timestamptz and l.created_at<m_end::timestamptz),0),
    'monthly_host_earning_diamonds',coalesce((select sum(l.streamer_diamonds) from public.zoonl_earning_ledger l
      where l.user_id=am.user_id and l.agency_id=p_agency_id and l.created_at>=m_start::timestamptz and l.created_at<m_end::timestamptz),0)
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
  where agency_id=p_agency_id and created_at>=m_start::timestamptz and created_at<m_end::timestamptz;

  return jsonb_build_object('agency_id',ag.id,'agency_name',ag.agency_name,
    'agency_code',ag.agency_code,'agency_status',ag.agency_status,
    'commission_percent',ag.commission_percent,'month_start',m_start,'month_end',m_end,
    'totals',totals,'hosts',hosts);
end;
$function$;


revoke all on function public.apply_zoonl_earning_ledger() from public,anon,authenticated;
revoke all on function public.owner_update_zoonl_earning_settings(jsonb) from public,anon,authenticated;
revoke all on function public.get_my_earning_dashboard(date) from public,anon;
revoke all on function public.get_my_agency_earning_report(uuid,date) from public,anon;
grant execute on function public.get_my_earning_dashboard(date) to authenticated;
grant execute on function public.get_my_agency_earning_report(uuid,date) to authenticated;
grant execute on function public.owner_update_zoonl_earning_settings(jsonb) to authenticated;
