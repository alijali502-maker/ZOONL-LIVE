
alter table public.room_live_sessions add column if not exists last_heartbeat_at timestamptz;
create unique index if not exists room_live_sessions_one_active_per_room_uidx on public.room_live_sessions(room_id) where ended_at is null;
create or replace function public.sync_zoonl_live_room_session()
returns trigger language plpgsql security definer set search_path=pg_catalog,public
as $$
begin
 if tg_op='INSERT' then
   if new.is_live=true then
     insert into public.room_live_sessions(room_id,stream_type,session_status,started_at,last_heartbeat_at,stream_provider,stream_channel_id)
     values(new.id,case when lower(coalesce(new.room_type,'video'))='audio' then 'audio' else 'video' end,'live',coalesce(new.created_at,now()),now(),'livekit',new.id::text);
   end if;
   return new;
 end if;
 if old.is_live is distinct from new.is_live then
   if new.is_live=true then
     update public.room_live_sessions set session_status='ended',ended_at=coalesce(ended_at,now()) where room_id=new.id and ended_at is null;
     insert into public.room_live_sessions(room_id,stream_type,session_status,started_at,last_heartbeat_at,stream_provider,stream_channel_id)
     values(new.id,case when lower(coalesce(new.room_type,'video'))='audio' then 'audio' else 'video' end,'live',now(),now(),'livekit',new.id::text);
   else
     update public.room_live_sessions set session_status='ended',ended_at=coalesce(ended_at,now()),last_heartbeat_at=coalesce(last_heartbeat_at,now())
     where room_id=new.id and ended_at is null;
   end if;
 end if;
 return new;
end;
$$;
drop trigger if exists trg_sync_zoonl_live_room_session on public.live_rooms;
create trigger trg_sync_zoonl_live_room_session after insert or update of is_live on public.live_rooms
for each row execute function public.sync_zoonl_live_room_session();
insert into public.room_live_sessions(room_id,stream_type,session_status,started_at,last_heartbeat_at,stream_provider,stream_channel_id)
select r.id,case when lower(coalesce(r.room_type,'video'))='audio' then 'audio' else 'video' end,'live',coalesce(r.created_at,now()),now(),'livekit',r.id::text
from public.live_rooms r where r.is_live=true
and not exists(select 1 from public.room_live_sessions s where s.room_id=r.id and s.ended_at is null)
on conflict do nothing;
create or replace function public.zoonl_live_session_heartbeat(p_room_id uuid)
returns boolean language plpgsql security definer set search_path=pg_catalog,public,auth
as $$
begin
 if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 update public.room_live_sessions s set last_heartbeat_at=now()
 from public.live_rooms r where s.room_id=p_room_id and r.id=s.room_id and r.owner_id=auth.uid()
 and r.is_live=true and s.ended_at is null;
 return found;
end;
$$;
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
$function$
;
revoke all on function public.sync_zoonl_live_room_session() from public,anon,authenticated;
revoke all on function public.zoonl_live_session_heartbeat(uuid) from public,anon;
grant execute on function public.zoonl_live_session_heartbeat(uuid) to authenticated;
revoke all on function public.get_my_earning_dashboard(date) from public,anon;
grant execute on function public.get_my_earning_dashboard(date) to authenticated;
