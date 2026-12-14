-- Applied to the ZOONL LIVE Supabase project as secure_topup_agent_pin_commission_credit_workflow.
-- This migration secures agent top-ups, adds owner-configurable agent commission,
-- and adds an auditable credit-request workflow.

alter table public.agency_members add column if not exists topup_agent_commission_percent numeric(5,2) not null default 0 check (topup_agent_commission_percent between 0 and 100);

create table if not exists public.topup_agent_security (
 id uuid primary key default gen_random_uuid(),
 agency_member_id uuid not null unique references public.agency_members(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 pin_hash text not null,
 failed_attempts integer not null default 0 check (failed_attempts>=0),
 locked_until timestamptz,
 pin_updated_at timestamptz not null default now(),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
alter table public.topup_agent_security enable row level security;
revoke all on public.topup_agent_security from anon,authenticated;

create table if not exists public.topup_agent_commission_ledger (
 id uuid primary key default gen_random_uuid(),
 agency_member_id uuid not null references public.agency_members(id),
 agent_user_id uuid not null references auth.users(id),
 agency_id uuid not null references public.agencies(id),
 topup_transaction_id uuid not null unique references public.topup_agent_transactions(id),
 sale_amount_usd numeric(18,2) not null check (sale_amount_usd>=0),
 commission_percent numeric(5,2) not null check (commission_percent between 0 and 100),
 commission_usd numeric(18,2) not null check (commission_usd>=0),
 created_at timestamptz not null default now()
);
alter table public.topup_agent_commission_ledger enable row level security;
revoke all on public.topup_agent_commission_ledger from anon,authenticated;

create table if not exists public.topup_agent_credit_requests (
 id uuid primary key default gen_random_uuid(),
 agency_member_id uuid not null references public.agency_members(id),
 agent_user_id uuid not null references auth.users(id),
 agency_id uuid not null references public.agencies(id),
 requested_coins bigint not null check (requested_coins>0),
 commission_earned_usd_snapshot numeric(18,2) not null default 0,
 request_status text not null default 'pending' check (request_status in ('pending','approved','rejected')),
 agent_note text,
 review_note text,
 reviewed_by uuid references auth.users(id),
 reviewed_at timestamptz,
 created_at timestamptz not null default now()
);
alter table public.topup_agent_credit_requests enable row level security;
revoke all on public.topup_agent_credit_requests from anon,authenticated;
create unique index if not exists topup_agent_one_pending_credit_request on public.topup_agent_credit_requests(agency_member_id) where request_status='pending';

create or replace function public.set_my_topup_agent_pin(p_agency_id uuid,p_pin text,p_current_pin text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,extensions as $$
declare v_uid uuid:=auth.uid(); v_member public.agency_members%rowtype; v_sec public.topup_agent_security%rowtype;
begin
 if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
 if p_pin is null or p_pin !~ '^[0-9]{6}$' then raise exception 'PIN_MUST_BE_SIX_DIGITS'; end if;
 select am.* into v_member from public.agency_members am join public.agencies a on a.id=am.agency_id
 where am.agency_id=p_agency_id and am.user_id=v_uid and am.is_topup_agent and am.member_status='active'
 and a.agency_status='approved' and a.agency_type in ('topup','both') for update of am;
 if not found then raise exception 'TOPUP_AGENT_ACCESS_REQUIRED'; end if;
 select * into v_sec from public.topup_agent_security where agency_member_id=v_member.id for update;
 if found then
  if v_sec.locked_until>now() then return jsonb_build_object('success',false,'error','AGENT_PIN_LOCKED'); end if;
  if p_current_pin is null or p_current_pin !~ '^[0-9]{6}$' or extensions.crypt(p_current_pin,v_sec.pin_hash)<>v_sec.pin_hash then
   update public.topup_agent_security set failed_attempts=failed_attempts+1,
    locked_until=case when failed_attempts+1>=5 then now()+interval '15 minutes' else null end,updated_at=now() where id=v_sec.id;
   return jsonb_build_object('success',false,'error','CURRENT_PIN_INVALID');
  end if;
  update public.topup_agent_security set pin_hash=extensions.crypt(p_pin,extensions.gen_salt('bf',12)),
   failed_attempts=0,locked_until=null,pin_updated_at=now(),updated_at=now() where id=v_sec.id;
 else
  insert into public.topup_agent_security(agency_member_id,user_id,pin_hash)
  values(v_member.id,v_uid,extensions.crypt(p_pin,extensions.gen_salt('bf',12)));
 end if;
 return jsonb_build_object('success',true,'pin_configured',true);
end $$;

drop function if exists public.agency_sell_topup_coins(uuid,text,bigint);
create or replace function public.agency_sell_topup_coins(p_agency_id uuid,p_receiver_zoonl_id text,p_coins bigint,p_pin text)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,extensions as $$
declare
 v_uid uuid:=auth.uid(); v_member public.agency_members%rowtype; v_sec public.topup_agent_security%rowtype;
 v_receiver_id uuid; v_receiver_name text; v_receiver_zoonl_id text; v_remaining bigint;
 v_wallet_tx_id uuid; v_ledger_id uuid; v_agency_name text; v_rate numeric(18,2);
 v_amount_usd numeric(18,2); v_tx text; v_message text; v_commission_percent numeric(5,2); v_commission_usd numeric(18,2);
begin
 if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
 if p_coins is null or p_coins<=0 then raise exception 'INVALID_TOPUP_AMOUNT'; end if;
 if length(trim(coalesce(p_receiver_zoonl_id,'')))<3 then raise exception 'RECIPIENT_ZOONL_ID_REQUIRED'; end if;
 if p_pin is null or p_pin !~ '^[0-9]{6}$' then raise exception 'AGENT_PIN_REQUIRED'; end if;
 select coins_per_usd into v_rate from public.zoonl_earning_settings where id=1;
 if v_rate is null or v_rate<=0 then raise exception 'COIN_RATE_UNAVAILABLE'; end if;
 select am.* into v_member from public.agency_members am join public.agencies a on a.id=am.agency_id
 where am.agency_id=p_agency_id and am.user_id=v_uid and am.is_topup_agent and am.member_status='active'
 and a.agency_status='approved' and a.agency_type in ('topup','both') for update of am;
 if not found then raise exception 'TOPUP_AGENT_ACCESS_REQUIRED'; end if;
 if coalesce(v_member.topup_balance_coins,0)<p_coins then raise exception 'INSUFFICIENT_TOPUP_STOCK'; end if;
 select * into v_sec from public.topup_agent_security where agency_member_id=v_member.id for update;
 if not found then return jsonb_build_object('success',false,'error','AGENT_PIN_NOT_SET'); end if;
 if v_sec.locked_until>now() then return jsonb_build_object('success',false,'error','AGENT_PIN_LOCKED'); end if;
 if extensions.crypt(p_pin,v_sec.pin_hash)<>v_sec.pin_hash then
  update public.topup_agent_security set failed_attempts=failed_attempts+1,
   locked_until=case when failed_attempts+1>=5 then now()+interval '15 minutes' else null end,updated_at=now() where id=v_sec.id;
  return jsonb_build_object('success',false,'error',case when v_sec.failed_attempts+1>=5 then 'AGENT_PIN_LOCKED' else 'AGENT_PIN_INVALID' end);
 end if;
 update public.topup_agent_security set failed_attempts=0,locked_until=null,updated_at=now() where id=v_sec.id;
 select upp.user_id,coalesce(upp.display_name,upp.username,p.display_name,p.username,'ZOONL User'),upp.zoonl_id
 into v_receiver_id,v_receiver_name,v_receiver_zoonl_id
 from public.user_public_profiles upp left join public.profiles p on p.id=upp.user_id
 where upp.zoonl_id=trim(p_receiver_zoonl_id) limit 1;
 if v_receiver_id is null then raise exception 'RECIPIENT_ZOONL_ID_NOT_FOUND'; end if;
 if v_receiver_id=v_uid then raise exception 'CANNOT_TOPUP_SELF'; end if;
 select agency_name into v_agency_name from public.agencies where id=p_agency_id;
 v_amount_usd:=round(p_coins::numeric/v_rate,2);
 v_commission_percent:=coalesce(v_member.topup_agent_commission_percent,0);
 v_commission_usd:=round(v_amount_usd*v_commission_percent/100,2);
 insert into public.wallets(user_id,coins,diamonds) values(v_receiver_id,p_coins,0)
 on conflict(user_id) do update set coins=public.wallets.coins+excluded.coins,updated_at=now();
 update public.agency_members set topup_balance_coins=coalesce(topup_balance_coins,0)-p_coins
 where id=v_member.id returning topup_balance_coins into v_remaining;
 insert into public.wallet_transactions(user_id,transaction_type,currency,amount,description)
 values(v_receiver_id,'agency_topup_purchase','coins',p_coins,'ZOONL LIVE • '||coalesce(v_agency_name,'Official Agency')||
 ' • Agent #'||v_member.official_topup_id::text||' • ZOONL ID '||v_receiver_zoonl_id) returning id into v_wallet_tx_id;
 insert into public.topup_agent_transactions(agency_id,agency_member_id,agent_user_id,official_topup_id,receiver_user_id,
 coins,wallet_transaction_id,amount_usd,coins_per_usd,agency_name_snapshot,receiver_zoonl_id_snapshot)
 values(p_agency_id,v_member.id,v_uid,v_member.official_topup_id,v_receiver_id,p_coins,v_wallet_tx_id,v_amount_usd,v_rate,
 v_agency_name,v_receiver_zoonl_id) returning id into v_ledger_id;
 insert into public.topup_agent_commission_ledger(agency_member_id,agent_user_id,agency_id,topup_transaction_id,
 sale_amount_usd,commission_percent,commission_usd)
 values(v_member.id,v_uid,p_agency_id,v_ledger_id,v_amount_usd,v_commission_percent,v_commission_usd);
 v_tx:='TOP-'||upper(substr(v_ledger_id::text,1,8));
 v_message:=concat_ws(E'\n','ZOONL LIVE • TOP-UP RECEIVED','Status: COMPLETED','Coins credited: '||p_coins::text,
 'USD value: $'||to_char(v_amount_usd,'FM999999990.00'),'Agency: '||coalesce(v_agency_name,'Official Agency'),
 'Official Agent ID: #'||v_member.official_topup_id::text,'Transaction: '||v_tx);
 insert into public.private_messages(sender_id,receiver_id,message,message_type,is_read,delivered_at)
 values(v_uid,v_receiver_id,v_message,'topup',false,now());
 return jsonb_build_object('success',true,'receiver_zoonl_id',v_receiver_zoonl_id,'receiver_name',v_receiver_name,
 'receiver_avatar_url',(select avatar_url from public.user_public_profiles where user_id=v_receiver_id),
 'coins_credited',p_coins,'amount_usd',v_amount_usd,'coins_per_usd',v_rate,'agency_name',v_agency_name,
 'official_topup_id',v_member.official_topup_id,'topup_balance_coins',v_remaining,'topup_transaction_id',v_ledger_id,
 'transaction_number',v_tx,'wallet_transaction_id',v_wallet_tx_id,'commission_percent',v_commission_percent,
 'commission_usd',v_commission_usd,'status','COMPLETED');
end $$;

create or replace function public.get_my_topup_agent_dashboard()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public,auth as $$
declare v_uid uuid:=auth.uid(); v_agents jsonb; v_history jsonb; v_requests jsonb; v_rate numeric(18,2); v_commission numeric(18,2);
begin
 if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
 select coins_per_usd into v_rate from public.zoonl_earning_settings where id=1;
 select coalesce(jsonb_agg(jsonb_build_object('member_id',am.id,'agency_id',a.id,'agency_name',a.agency_name,
 'agency_code',a.agency_code,'country',a.country,'official_topup_id',am.official_topup_id,
 'topup_balance_coins',coalesce(am.topup_balance_coins,0),'official_whatsapp_number',a.official_whatsapp_number,
 'member_status',am.member_status,'commission_percent',coalesce(am.topup_agent_commission_percent,0),
 'commission_earned_usd',coalesce((select sum(l.commission_usd) from public.topup_agent_commission_ledger l where l.agency_member_id=am.id),0),
 'pin_is_set',exists(select 1 from public.topup_agent_security s where s.agency_member_id=am.id)) order by am.joined_at desc),'[]'::jsonb)
 into v_agents from public.agency_members am join public.agencies a on a.id=am.agency_id
 where am.user_id=v_uid and am.is_topup_agent and am.member_status='active' and a.agency_status='approved' and a.agency_type in ('topup','both');
 select coalesce(jsonb_agg(jsonb_build_object('id',t.id,'transaction_number','TOP-'||upper(substr(t.id::text,1,8)),
 'agency_id',t.agency_id,'agency_name',coalesce(t.agency_name_snapshot,a.agency_name),'official_topup_id',t.official_topup_id,
 'receiver_user_id',t.receiver_user_id,'receiver_name',coalesce(p.display_name,upp.display_name,upp.username,'ZOONL User'),
 'receiver_zoonl_id',coalesce(t.receiver_zoonl_id_snapshot,upp.zoonl_id),'receiver_avatar_url',upp.avatar_url,
 'coins',t.coins,'amount_usd',t.amount_usd,'coins_per_usd',t.coins_per_usd,'status','COMPLETED','created_at',t.created_at,
 'commission_percent',coalesce(cl.commission_percent,0),'commission_usd',coalesce(cl.commission_usd,0)) order by t.created_at desc),'[]'::jsonb)
 into v_history from public.topup_agent_transactions t join public.agencies a on a.id=t.agency_id
 left join public.profiles p on p.id=t.receiver_user_id left join public.user_public_profiles upp on upp.user_id=t.receiver_user_id
 left join public.topup_agent_commission_ledger cl on cl.topup_transaction_id=t.id where t.agent_user_id=v_uid;
 select coalesce(sum(l.commission_usd),0) into v_commission from public.topup_agent_commission_ledger l where l.agent_user_id=v_uid;
 select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'member_id',r.agency_member_id,'agency_id',r.agency_id,
 'requested_coins',r.requested_coins,'commission_earned_usd_snapshot',r.commission_earned_usd_snapshot,
 'status',r.request_status,'agent_note',r.agent_note,'review_note',r.review_note,'created_at',r.created_at,'reviewed_at',r.reviewed_at)
 order by r.created_at desc),'[]'::jsonb) into v_requests from public.topup_agent_credit_requests r where r.agent_user_id=v_uid;
 return jsonb_build_object('agents',v_agents,'history',v_history,'coins_per_usd',v_rate,
 'commission_earned_usd',v_commission,'credit_requests',v_requests);
end $$;

create or replace function public.owner_set_topup_agent_commission(p_member_id uuid,p_commission_percent numeric)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth as $$
begin
 if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 if p_commission_percent is null or p_commission_percent<0 or p_commission_percent>100 then raise exception 'INVALID_COMMISSION_PERCENT'; end if;
 update public.agency_members set topup_agent_commission_percent=p_commission_percent where id=p_member_id and is_topup_agent=true;
 if not found then raise exception 'TOPUP_AGENT_NOT_FOUND'; end if;
 insert into public.admin_audit_logs(admin_id,action_type,target_table,target_id,action_details)
 values(auth.uid(),'topup_agent_commission_updated','agency_members',p_member_id,jsonb_build_object('commission_percent',p_commission_percent));
 return jsonb_build_object('success',true,'member_id',p_member_id,'commission_percent',p_commission_percent);
end $$;

create or replace function public.request_topup_agent_credit(p_member_id uuid,p_requested_coins bigint,p_agent_note text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth as $$
declare v_member public.agency_members%rowtype; v_earned numeric(18,2); v_request uuid; v_owner uuid;
begin
 if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
 if p_requested_coins is null or p_requested_coins<=0 then raise exception 'INVALID_CREDIT_AMOUNT'; end if;
 select am.* into v_member from public.agency_members am join public.agencies a on a.id=am.agency_id
 where am.id=p_member_id and am.user_id=auth.uid() and am.is_topup_agent and am.member_status='active'
 and a.agency_status='approved' for update of am;
 if not found then raise exception 'TOPUP_AGENT_ACCESS_REQUIRED'; end if;
 select coalesce(sum(commission_usd),0) into v_earned from public.topup_agent_commission_ledger where agency_member_id=v_member.id;
 if v_earned<=0 then raise exception 'COMMISSION_REQUIRED_BEFORE_CREDIT_REQUEST'; end if;
 insert into public.topup_agent_credit_requests(agency_member_id,agent_user_id,agency_id,requested_coins,commission_earned_usd_snapshot,agent_note)
 values(v_member.id,auth.uid(),v_member.agency_id,p_requested_coins,v_earned,nullif(trim(p_agent_note),'')) returning id into v_request;
 select owner_user_id into v_owner from public.owner_control_settings where id=1;
 if v_owner is not null then insert into public.user_notifications(user_id,title,body,notification_type)
 values(v_owner,'Top-up agent credit request','An official Top-up Agent requested '||p_requested_coins::text||
 ' coins. Review it in Owner Portal > Top-up Agents.','topup_agent_credit'); end if;
 return jsonb_build_object('success',true,'request_id',v_request,'commission_earned_usd',v_earned);
end $$;

create or replace function public.owner_list_topup_agent_credit_requests()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public,auth as $$
declare v_rows jsonb;
begin
 if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'member_id',r.agency_member_id,'agency_id',r.agency_id,
 'agent_user_id',r.agent_user_id,'agent_name',coalesce(p.display_name,upp.display_name,upp.username,'Agent'),
 'agent_zoonl_id',upp.zoonl_id,'agency_name',a.agency_name,'requested_coins',r.requested_coins,
 'commission_earned_usd',r.commission_earned_usd_snapshot,'status',r.request_status,'agent_note',r.agent_note,
 'review_note',r.review_note,'created_at',r.created_at) order by r.created_at desc),'[]'::jsonb)
 into v_rows from public.topup_agent_credit_requests r join public.agencies a on a.id=r.agency_id
 left join public.profiles p on p.id=r.agent_user_id left join public.user_public_profiles upp on upp.user_id=r.agent_user_id;
 return v_rows;
end $$;

create or replace function public.owner_review_topup_agent_credit_request(p_request_id uuid,p_decision text,p_review_note text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth as $$
declare v_request public.topup_agent_credit_requests%rowtype; v_balance bigint;
begin
 if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 if lower(trim(coalesce(p_decision,''))) not in ('approved','rejected') then raise exception 'INVALID_DECISION'; end if;
 select * into v_request from public.topup_agent_credit_requests where id=p_request_id for update;
 if not found then raise exception 'CREDIT_REQUEST_NOT_FOUND'; end if;
 if v_request.request_status<>'pending' then raise exception 'CREDIT_REQUEST_ALREADY_REVIEWED'; end if;
 if lower(trim(p_decision))='approved' then
  update public.agency_members set topup_balance_coins=coalesce(topup_balance_coins,0)+v_request.requested_coins
  where id=v_request.agency_member_id and user_id=v_request.agent_user_id returning topup_balance_coins into v_balance;
  if not found then raise exception 'TOPUP_AGENT_NOT_FOUND'; end if;
 end if;
 update public.topup_agent_credit_requests set request_status=lower(trim(p_decision)),reviewed_by=auth.uid(),
 reviewed_at=now(),review_note=nullif(trim(p_review_note),'') where id=p_request_id;
 insert into public.user_notifications(user_id,title,body,notification_type)
 values(v_request.agent_user_id,'Top-up credit request '||upper(lower(trim(p_decision))),
 case when lower(trim(p_decision))='approved' then 'Your request for '||v_request.requested_coins::text||
 ' coins was approved. Your available stock is now '||coalesce(v_balance,0)::text||' coins.'
 else 'Your request for '||v_request.requested_coins::text||' coins was not approved. '||
 coalesce(nullif(trim(p_review_note),''),'Please contact the Owner.') end,'topup_agent_credit');
 insert into public.admin_audit_logs(admin_id,action_type,target_table,target_id,action_details)
 values(auth.uid(),'topup_agent_credit_'||lower(trim(p_decision)),'topup_agent_credit_requests',p_request_id,
 jsonb_build_object('requested_coins',v_request.requested_coins,'agent_user_id',v_request.agent_user_id));
 return jsonb_build_object('success',true,'status',lower(trim(p_decision)),'requested_coins',v_request.requested_coins,'new_stock',v_balance);
end $$;

create or replace function public.owner_list_topup_agents()
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth as $$
begin
 if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('member_id',am.id,'agency_id',a.id,'agency_name',a.agency_name,
 'agency_code',a.agency_code,'agency_type',a.agency_type,'user_id',am.user_id,
 'display_name',coalesce(p.display_name,upp.display_name,upp.username,'ZOONL User'),'zoonl_id',upp.zoonl_id,
 'official_topup_id',am.official_topup_id,'topup_balance_coins',am.topup_balance_coins,'member_status',am.member_status,
 'commission_percent',coalesce(am.topup_agent_commission_percent,0),
 'commission_earned_usd',coalesce((select sum(l.commission_usd) from public.topup_agent_commission_ledger l where l.agency_member_id=am.id),0),
 'pin_is_set',exists(select 1 from public.topup_agent_security s where s.agency_member_id=am.id),'joined_at',am.joined_at)
 order by am.joined_at desc) from public.agency_members am join public.agencies a on a.id=am.agency_id
 left join public.profiles p on p.id=am.user_id left join public.user_public_profiles upp on upp.user_id=am.user_id
 where am.is_topup_agent and am.member_status='active' and a.agency_status='approved' and a.agency_type in ('topup','both')),'[]'::jsonb);
end $$;

revoke all on function public.agency_sell_topup_coins(uuid,text,bigint,text) from public,anon;
grant execute on function public.agency_sell_topup_coins(uuid,text,bigint,text) to authenticated;
revoke all on function public.set_my_topup_agent_pin(uuid,text,text) from public,anon;
grant execute on function public.set_my_topup_agent_pin(uuid,text,text) to authenticated;
revoke all on function public.request_topup_agent_credit(uuid,bigint,text) from public,anon;
grant execute on function public.request_topup_agent_credit(uuid,bigint,text) to authenticated;
revoke all on function public.owner_set_topup_agent_commission(uuid,numeric) from public,anon;
grant execute on function public.owner_set_topup_agent_commission(uuid,numeric) to authenticated;
revoke all on function public.owner_list_topup_agent_credit_requests() from public,anon;
grant execute on function public.owner_list_topup_agent_credit_requests() to authenticated;
revoke all on function public.owner_review_topup_agent_credit_request(uuid,text,text) from public,anon;
grant execute on function public.owner_review_topup_agent_credit_request(uuid,text,text) to authenticated;
revoke all on function public.owner_list_topup_agents() from public,anon;
grant execute on function public.owner_list_topup_agents() to authenticated;
revoke all on function public.get_my_topup_agent_dashboard() from public,anon;
grant execute on function public.get_my_topup_agent_dashboard() to authenticated;
