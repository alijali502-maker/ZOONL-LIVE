create table if not exists public.svip_topup_reward_rules (
  id uuid primary key default gen_random_uuid(),
  min_coins bigint not null check (min_coins > 0),
  duration_days integer not null check (duration_days between 1 and 365),
  is_active boolean not null default true,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists svip_topup_reward_rules_min_coins_key on public.svip_topup_reward_rules(min_coins);
alter table public.svip_topup_reward_rules enable row level security;
revoke all on public.svip_topup_reward_rules from anon;
grant select,insert,update,delete on public.svip_topup_reward_rules to authenticated;
drop policy if exists svip_topup_reward_owner_all on public.svip_topup_reward_rules;
create policy svip_topup_reward_owner_all on public.svip_topup_reward_rules
 for all to authenticated using (public.is_zoonl_owner()) with check (public.is_zoonl_owner());

create or replace function public.owner_upsert_svip_topup_reward(p_id uuid,p_min_coins bigint,p_duration_days integer,p_is_active boolean)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth as $$
declare v_id uuid;
begin
 if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 if p_min_coins is null or p_min_coins<1 or p_min_coins>1000000000000
    or p_duration_days is null or p_duration_days<1 or p_duration_days>365
    or p_is_active is null then raise exception 'INVALID_SVIP_REWARD'; end if;
 if p_id is null then
  insert into public.svip_topup_reward_rules(min_coins,duration_days,is_active,created_by)
  values(p_min_coins,p_duration_days,p_is_active,auth.uid()) returning id into v_id;
 else
  update public.svip_topup_reward_rules set min_coins=p_min_coins,duration_days=p_duration_days,is_active=p_is_active,updated_at=now()
  where id=p_id returning id into v_id;
  if v_id is null then raise exception 'SVIP_REWARD_NOT_FOUND'; end if;
 end if;
 return jsonb_build_object('success',true,'id',v_id);
end $$;

create or replace function public.owner_delete_svip_topup_reward(p_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth as $$
begin
 if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 delete from public.svip_topup_reward_rules where id=p_id;
 return jsonb_build_object('success',true);
end $$;

create or replace function public.buy_zoonl_svip()
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth as $$
declare v_user uuid:=auth.uid(); v_tier public.prime_tiers%rowtype; v_wallet bigint; v_expiry timestamptz; v_membership uuid;
begin
 if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
 select * into v_tier from public.prime_tiers where id=4 and is_active=true for update;
 if not found then raise exception 'SVIP_STORE_UNAVAILABLE'; end if;
 select coins into v_wallet from public.wallets where user_id=v_user for update;
 if not found or coalesce(v_wallet,0)<v_tier.coin_price then raise exception 'INSUFFICIENT_COINS'; end if;
 update public.wallets set coins=coins-v_tier.coin_price,updated_at=now() where user_id=v_user;
 select id,expires_at into v_membership,v_expiry from public.user_prime_memberships
 where user_id=v_user and prime_tier_id=4 and is_active=true and (expires_at is null or expires_at>now())
 order by expires_at desc nulls last limit 1 for update;
 if v_membership is not null then
  update public.user_prime_memberships set expires_at=greatest(coalesce(v_expiry,now()),now())+make_interval(days=>v_tier.duration_days)
  where id=v_membership returning expires_at into v_expiry;
 else
  update public.user_prime_memberships set is_active=false where user_id=v_user and is_active=true;
  insert into public.user_prime_memberships(user_id,prime_tier_id,started_at,expires_at,is_active)
  values(v_user,4,now(),now()+make_interval(days=>v_tier.duration_days),true)
  returning id,expires_at into v_membership,v_expiry;
 end if;
 insert into public.wallet_transactions(user_id,transaction_type,currency,amount,reference_id,description)
 values(v_user,'svip_purchase','coins',-v_tier.coin_price,v_membership,'Purchased ZOONL SVIP');
 return jsonb_build_object('success',true,'membership_id',v_membership,'expires_at',v_expiry,'coin_price',v_tier.coin_price,'duration_days',v_tier.duration_days);
end $$;

create or replace function private.apply_svip_topup_reward()
returns trigger language plpgsql security definer set search_path=pg_catalog,public,auth,private as $$
declare v_rule public.svip_topup_reward_rules%rowtype; v_expiry timestamptz; v_membership uuid;
begin
 if new.request_status='approved' and old.request_status is distinct from 'approved' then
  select * into v_rule from public.svip_topup_reward_rules where is_active=true and min_coins<=new.coins order by min_coins desc limit 1;
  if found and exists(select 1 from public.prime_tiers where id=4 and is_active=true) then
   select id,expires_at into v_membership,v_expiry from public.user_prime_memberships
    where user_id=new.user_id and prime_tier_id=4 and is_active=true and (expires_at is null or expires_at>now())
    order by expires_at desc nulls last limit 1 for update;
   if v_membership is not null then
    update public.user_prime_memberships set expires_at=greatest(coalesce(v_expiry,now()),now())+make_interval(days=>v_rule.duration_days) where id=v_membership;
   else
    update public.user_prime_memberships set is_active=false where user_id=new.user_id and is_active=true;
    insert into public.user_prime_memberships(user_id,prime_tier_id,started_at,expires_at,is_active)
    values(new.user_id,4,now(),now()+make_interval(days=>v_rule.duration_days),true);
   end if;
  end if;
 end if;
 return new;
end $$;
drop trigger if exists trg_apply_svip_topup_reward on public.manual_topup_requests;
create trigger trg_apply_svip_topup_reward after update of request_status on public.manual_topup_requests
for each row execute function private.apply_svip_topup_reward();

create or replace function public.moderate_live_chat_user(p_room_id uuid,p_target_user_id uuid,p_muted boolean default true,p_reason text default '',p_duration_minutes integer default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,private as $$
declare v_actor uuid:=auth.uid(); v_room public.live_rooms%rowtype; v_room_role text; v_global boolean:=false; v_has_svip boolean:=false;
begin
 if v_actor is null then raise exception 'LOGIN_REQUIRED'; end if;
 if p_room_id is null or p_target_user_id is null then raise exception 'ROOM_AND_TARGET_REQUIRED'; end if;
 if p_target_user_id=v_actor then raise exception 'CANNOT_MODERATE_SELF'; end if;
 if p_duration_minutes is not null and (p_duration_minutes<1 or p_duration_minutes>10080) then raise exception 'INVALID_MUTE_DURATION'; end if;
 select * into v_room from public.live_rooms where id=p_room_id and is_live=true for share;
 if not found then raise exception 'ROOM_NOT_LIVE'; end if;
 if p_target_user_id=v_room.owner_id then raise exception 'CANNOT_MODERATE_ROOM_HOST'; end if;
 select moderator_role into v_room_role from public.room_moderators where room_id=p_room_id and user_id=v_actor;
 v_global:=public.is_zoonl_owner() or public.is_zoonl_admin_allowed('moderate_live_chat');
 select exists(select 1 from public.user_prime_memberships m where m.user_id=v_actor and m.prime_tier_id=4 and m.is_active=true and (m.expires_at is null or m.expires_at>now())) into v_has_svip;
 if v_room.owner_id is distinct from v_actor and not v_global and v_room_role is null then raise exception 'MODERATE_LIVE_CHAT_PERMISSION_REQUIRED'; end if;
 if v_room_role is not null and not v_global and not v_has_svip then raise exception 'SVIP_REQUIRED_FOR_ROOM_MODERATION'; end if;
 if v_room_role is not null and not v_global and upper(v_room_role) not in ('SUPER_ADMIN','SUPER ADMIN') and p_duration_minutes is not null then raise exception 'ROOM_ADMIN_CAN_ONLY_MUTE_CHAT'; end if;
 if not exists(select 1 from public.live_room_members where room_id=p_room_id and user_id=p_target_user_id) then raise exception 'TARGET_NOT_IN_ROOM'; end if;
 if p_muted then
  insert into public.live_room_chat_mutes(room_id,muted_user_id,muted_by,reason,expires_at)
  values(p_room_id,p_target_user_id,v_actor,left(coalesce(p_reason,''),240),case when p_duration_minutes is null then null else now()+make_interval(mins=>p_duration_minutes) end)
  on conflict(room_id,muted_user_id) do update set muted_by=excluded.muted_by,reason=excluded.reason,created_at=now(),expires_at=excluded.expires_at;
 else
  delete from public.live_room_chat_mutes where room_id=p_room_id and muted_user_id=p_target_user_id;
 end if;
 return jsonb_build_object('success',true,'muted',p_muted,'target_user_id',p_target_user_id);
end $$;

revoke all on function public.owner_upsert_svip_topup_reward(uuid,bigint,integer,boolean) from public,anon;
revoke all on function public.owner_delete_svip_topup_reward(uuid) from public,anon;
revoke all on function public.buy_zoonl_svip() from public,anon;
revoke all on function public.moderate_live_chat_user(uuid,uuid,boolean,text,integer) from public,anon;
grant execute on function public.owner_upsert_svip_topup_reward(uuid,bigint,integer,boolean) to authenticated;
grant execute on function public.owner_delete_svip_topup_reward(uuid) to authenticated;
grant execute on function public.buy_zoonl_svip() to authenticated;
grant execute on function public.moderate_live_chat_user(uuid,uuid,boolean,text,integer) to authenticated;

insert into public.svip_topup_reward_rules(min_coins,duration_days,is_active,created_by)
select 500000,7,true,owner_user_id from public.owner_control_settings where id=1
on conflict(min_coins) do nothing;