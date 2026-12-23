-- Room-scoped moderation hierarchy, timed kicks and permanent room blacklist.
-- A room blacklist is scoped to one live room; it does not erase a public account globally.

create table if not exists public.live_room_member_restrictions (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.live_rooms(id) on delete cascade,
  target_user_id uuid not null references auth.users(id) on delete cascade,
  restriction_type text not null check (restriction_type in ('KICK','BLACKLIST')),
  reason text not null default '',
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  expires_at timestamptz,
  constraint live_room_member_restrictions_expiry check (
    (restriction_type='BLACKLIST' and expires_at is null) or
    (restriction_type='KICK' and expires_at is not null)
  ),
  unique(room_id,target_user_id)
);
create index if not exists live_room_member_restrictions_active_idx
  on public.live_room_member_restrictions(room_id,target_user_id,expires_at);
alter table public.live_room_member_restrictions enable row level security;
revoke all on public.live_room_member_restrictions from anon, authenticated;
grant select on public.live_room_member_restrictions to authenticated;
drop policy if exists live_room_restrictions_host_or_target_read on public.live_room_member_restrictions;
create policy live_room_restrictions_host_or_target_read on public.live_room_member_restrictions
for select to authenticated using (
  target_user_id=auth.uid() or exists(
    select 1 from public.live_rooms r where r.id=room_id and r.owner_id=auth.uid()
  )
);

create or replace function public.live_room_user_is_restricted(p_room_id uuid,p_user_id uuid)
returns boolean language sql stable security definer
set search_path=pg_catalog,public,auth
as $$
 select exists(
   select 1 from public.live_room_member_restrictions x
   where x.room_id=p_room_id and x.target_user_id=p_user_id
     and (x.restriction_type='BLACKLIST' or x.expires_at>now())
 );
$$;

create or replace function public.enforce_live_room_member_restriction()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,auth
as $$
begin
 if public.live_room_user_is_restricted(new.room_id,new.user_id) then
   raise exception 'LIVE_ROOM_ACCESS_RESTRICTED';
 end if;
 return new;
end;
$$;
drop trigger if exists trg_enforce_live_room_member_restriction on public.live_room_members;
create trigger trg_enforce_live_room_member_restriction
before insert on public.live_room_members
for each row execute function public.enforce_live_room_member_restriction();

create or replace function public.enforce_live_room_seat_restriction()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,auth
as $$
begin
 if new.user_id is not null and public.live_room_user_is_restricted(new.room_id,new.user_id) then
   raise exception 'LIVE_ROOM_ACCESS_RESTRICTED';
 end if;
 return new;
end;
$$;
drop trigger if exists trg_enforce_live_room_seat_restriction on public.room_guest_seats;
create trigger trg_enforce_live_room_seat_restriction
before insert or update of user_id,room_id on public.room_guest_seats
for each row execute function public.enforce_live_room_seat_restriction();

create or replace function public.enforce_live_room_chat_mute()
returns trigger language plpgsql security definer
set search_path=pg_catalog,public,auth
as $$
begin
 if exists(
   select 1 from public.live_room_chat_mutes m
   where m.room_id=new.room_id and m.muted_user_id=new.sender_id
     and (m.expires_at is null or m.expires_at>now())
 ) then
   raise exception 'LIVE_ROOM_CHAT_MUTED';
 end if;
 if public.live_room_user_is_restricted(new.room_id,new.sender_id) then
   raise exception 'LIVE_ROOM_ACCESS_RESTRICTED';
 end if;
 return new;
end;
$$;
drop trigger if exists trg_enforce_live_room_chat_mute on public.chat_messages;
create trigger trg_enforce_live_room_chat_mute
before insert on public.chat_messages
for each row execute function public.enforce_live_room_chat_mute();

create or replace function public.moderate_live_chat_user(
 p_room_id uuid,p_target_user_id uuid,p_muted boolean default true,
 p_reason text default '',p_duration_minutes integer default null
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth,private
as $$
declare
 v_actor uuid:=auth.uid(); v_room public.live_rooms%rowtype;
 v_role text; v_actor_tier integer:=0; v_target_tier integer:=0;
 v_global boolean:=false; v_is_host boolean:=false;
begin
 if v_actor is null then raise exception 'LOGIN_REQUIRED'; end if;
 if p_room_id is null or p_target_user_id is null then raise exception 'ROOM_AND_TARGET_REQUIRED'; end if;
 if p_target_user_id=v_actor then raise exception 'CANNOT_MODERATE_SELF'; end if;
 if p_duration_minutes is not null and (p_duration_minutes<1 or p_duration_minutes>43200) then raise exception 'INVALID_MUTE_DURATION'; end if;
 select * into v_room from public.live_rooms where id=p_room_id and is_live=true for share;
 if not found then raise exception 'ROOM_NOT_LIVE'; end if;
 if p_target_user_id=v_room.owner_id then raise exception 'CANNOT_MODERATE_ROOM_HOST'; end if;
 v_is_host:=v_room.owner_id=v_actor;
 select moderator_role into v_role from public.room_moderators where room_id=p_room_id and user_id=v_actor;
 v_global:=public.is_zoonl_owner() or public.is_zoonl_admin_allowed('moderate_live_chat');
 select coalesce(max(case when t.id in (7,8,9) then 2 when t.id in (4,6) then 1 else 0 end),0)
 into v_actor_tier
 from public.user_prime_memberships m join public.prime_tiers t on t.id=m.prime_tier_id
 where m.user_id=v_actor and m.is_active=true and (m.expires_at is null or m.expires_at>now());
 select coalesce(max(case when t.id in (7,8,9) then 2 when t.id in (4,6) then 1 else 0 end),0)
 into v_target_tier
 from public.user_prime_memberships m join public.prime_tiers t on t.id=m.prime_tier_id
 where m.user_id=p_target_user_id and m.is_active=true and (m.expires_at is null or m.expires_at>now());
 if not v_is_host and not v_global and v_role is null then raise exception 'MODERATE_LIVE_CHAT_PERMISSION_REQUIRED'; end if;
 if not v_is_host and not v_global then
   if v_actor_tier=0 then raise exception 'SVIP_REQUIRED_FOR_ROOM_MODERATION'; end if;
   if upper(v_role) not in ('ADMIN','SUPER_ADMIN','SUPER ADMIN') then raise exception 'INVALID_ROOM_ROLE'; end if;
   if v_target_tier>v_actor_tier then raise exception 'TARGET_TIER_PROTECTED'; end if;
   if upper(v_role) in ('ADMIN') and v_target_tier>0 then
     -- Normal Admin is chat-only and cannot moderate SVIP/VVIP members.
     raise exception 'ROOM_ADMIN_CANNOT_MODERATE_PREMIUM_MEMBER';
   end if;
 end if;
 if not exists(select 1 from public.live_room_members where room_id=p_room_id and user_id=p_target_user_id) then
   raise exception 'TARGET_NOT_IN_ROOM';
 end if;
 if p_muted then
   insert into public.live_room_chat_mutes(room_id,muted_user_id,muted_by,reason,expires_at)
   values(p_room_id,p_target_user_id,v_actor,left(coalesce(p_reason,''),240),
     case when p_duration_minutes is null then null else now()+make_interval(mins=>p_duration_minutes) end)
   on conflict(room_id,muted_user_id) do update set muted_by=excluded.muted_by,
     reason=excluded.reason,created_at=now(),expires_at=excluded.expires_at;
 else
   delete from public.live_room_chat_mutes where room_id=p_room_id and muted_user_id=p_target_user_id;
 end if;
 return jsonb_build_object('success',true,'muted',p_muted,'target_user_id',p_target_user_id);
end;
$$;

create or replace function public.remove_room_moderator_role(p_room_id uuid,p_target_user_id uuid)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth
as $$
declare v_room public.live_rooms%rowtype;
begin
 if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 select * into v_room from public.live_rooms where id=p_room_id for update;
 if not found then raise exception 'ROOM_NOT_FOUND'; end if;
 if v_room.owner_id<>auth.uid() then raise exception 'HOST_ONLY'; end if;
 if p_target_user_id=v_room.owner_id then raise exception 'CANNOT_REMOVE_HOST';
 delete from public.room_moderators where room_id=p_room_id and user_id=p_target_user_id;
 update public.room_moderator_requests set status='REVOKED',responded_at=now()
 where room_id=p_room_id and target_user_id=p_target_user_id and status in ('PENDING','ACCEPTED');
 return jsonb_build_object('success',true,'role_removed',true);
end;
$$;

create or replace function public.moderate_live_room_member(
 p_room_id uuid,p_target_user_id uuid,p_action text,p_duration_minutes integer default null,p_reason text default ''
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth
as $$
declare
 v_actor uuid:=auth.uid(); v_room public.live_rooms%rowtype;
 v_role text; v_actor_tier integer:=0; v_target_tier integer:=0;
 v_is_host boolean:=false; v_action text:=upper(btrim(coalesce(p_action,'')));
begin
 if v_actor is null then raise exception 'LOGIN_REQUIRED'; end if;
 if v_action not in ('KICK','BLACKLIST','UNBLACKLIST') then raise exception 'INVALID_MEMBER_ACTION'; end if;
 if p_target_user_id is null or p_target_user_id=v_actor then raise exception 'INVALID_TARGET'; end if;
 if p_duration_minutes is not null and (p_duration_minutes<1 or p_duration_minutes>43200) then raise exception 'INVALID_KICK_DURATION'; end if;
 if v_action='KICK' and p_duration_minutes is null then raise exception 'KICK_DURATION_REQUIRED';
 select * into v_room from public.live_rooms where id=p_room_id and is_live=true for update;
 if not found then raise exception 'ROOM_NOT_LIVE'; end if;
 if p_target_user_id=v_room.owner_id then raise exception 'CANNOT_MODERATE_ROOM_HOST'; end if;
 v_is_host:=v_room.owner_id=v_actor;
 select moderator_role into v_role from public.room_moderators where room_id=p_room_id and user_id=v_actor;
 select coalesce(max(case when t.id in (7,8,9) then 2 when t.id in (4,6) then 1 else 0 end),0)
 into v_actor_tier from public.user_prime_memberships m join public.prime_tiers t on t.id=m.prime_tier_id
 where m.user_id=v_actor and m.is_active=true and (m.expires_at is null or m.expires_at>now());
 select coalesce(max(case when t.id in (7,8,9) then 2 when t.id in (4,6) then 1 else 0 end),0)
 into v_target_tier from public.user_prime_memberships m join public.prime_tiers t on t.id=m.prime_tier_id
 where m.user_id=p_target_user_id and m.is_active=true and (m.expires_at is null or m.expires_at>now());
 if v_action='UNBLACKLIST' then
   if not v_is_host then raise exception 'HOST_ONLY'; end if;
   delete from public.live_room_member_restrictions where room_id=p_room_id and target_user_id=p_target_user_id;
   return jsonb_build_object('success',true,'unblacklisted',true);
 end if;
 if not v_is_host then
   if upper(coalesce(v_role,'')) not in ('SUPER_ADMIN','SUPER ADMIN') then raise exception 'SUPER_ADMIN_REQUIRED'; end if;
   if v_actor_tier<1 then raise exception 'SVIP_REQUIRED_FOR_ROOM_MODERATION'; end if;
   if v_target_tier>v_actor_tier then raise exception 'TARGET_TIER_PROTECTED';
   if exists(select 1 from public.room_moderators where room_id=p_room_id and user_id=p_target_user_id) then
     raise exception 'HOST_MUST_REMOVE_ADMIN_ROLE_FIRST';
   end if;
 end if;
 if v_action='BLACKLIST' and not v_is_host then raise exception 'HOST_ONLY';
 if v_action='KICK' and p_duration_minutes is null then raise exception 'KICK_DURATION_REQUIRED';
 insert into public.live_room_member_restrictions(room_id,target_user_id,restriction_type,reason,created_by,expires_at)
 values(p_room_id,p_target_user_id,v_action,left(coalesce(p_reason,''),240),v_actor,
   case when v_action='BLACKLIST' then null else now()+make_interval(mins=>p_duration_minutes) end)
 on conflict(room_id,target_user_id) do update set restriction_type=excluded.restriction_type,
   reason=excluded.reason,created_by=excluded.created_by,created_at=now(),expires_at=excluded.expires_at;
 delete from public.room_guest_seats where room_id=p_room_id and user_id=p_target_user_id;
 delete from public.live_room_members where room_id=p_room_id and user_id=p_target_user_id;
 delete from public.live_room_chat_mutes where room_id=p_room_id and muted_user_id=p_target_user_id;
 return jsonb_build_object('success',true,'action',v_action,'expires_at',
   case when v_action='BLACKLIST' then null else (now()+make_interval(mins=>p_duration_minutes)) end);
end;
$$;

-- A Super Admin may appoint ADMIN only; only the host may appoint SUPER_ADMIN.
create or replace function public.request_room_moderator(
 p_room_id uuid,p_target_zoonl_id text,p_moderator_role text default 'ADMIN'
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth
as $$
declare v_target uuid; v_owner uuid; v_request uuid; v_role text; v_actor_tier integer:=0;
begin
 if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 if p_moderator_role not in ('ADMIN','SUPER_ADMIN') then raise exception 'INVALID_ROOM_ROLE'; end if;
 select owner_id into v_owner from public.live_rooms where id=p_room_id and is_live=true;
 if v_owner is null then raise exception 'ROOM_NOT_LIVE'; end if;
 if v_owner<>auth.uid() then
   select moderator_role into v_role from public.room_moderators where room_id=p_room_id and user_id=auth.uid();
   if upper(coalesce(v_role,'')) not in ('SUPER_ADMIN','SUPER ADMIN') then raise exception 'HOST_OR_SUPER_ADMIN_REQUIRED'; end if;
   if p_moderator_role<>'ADMIN' then raise exception 'SUPER_ADMIN_CAN_APPOINT_ADMIN_ONLY'; end if;
   select coalesce(max(case when t.id in (7,8,9) then 2 when t.id in (4,6) then 1 else 0 end),0)
   into v_actor_tier from public.user_prime_memberships m join public.prime_tiers t on t.id=m.prime_tier_id
   where m.user_id=auth.uid() and m.is_active=true and (m.expires_at is null or m.expires_at>now());
   if v_actor_tier<1 then raise exception 'SVIP_REQUIRED_FOR_ROOM_MODERATION'; end if;
 end if;
 select user_id into v_target from public.user_public_profiles where zoonl_id=btrim(coalesce(p_target_zoonl_id,'')) limit 1;
 if v_target is null then raise exception 'USER_NOT_FOUND'; end if;
 if v_target=auth.uid() or v_target=v_owner then raise exception 'INVALID_MODERATOR_TARGET'; end if;
 if exists(select 1 from public.room_moderators where room_id=p_room_id and user_id=v_target) then raise exception 'ALREADY_ROOM_MODERATOR'; end if;
 insert into public.room_moderator_requests(room_id,requested_by,target_user_id,moderator_role)
 values(p_room_id,auth.uid(),v_target,p_moderator_role) returning id into v_request;
 insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
 values(v_target,'Live Room Admin Invitation','The host or Super Admin invited you as a room '||p_moderator_role||'. Accept or reject this invitation.','room_moderator_request',v_request,false);
 return jsonb_build_object('success',true,'request_id',v_request,'status','PENDING');
end;
$$;

create or replace function public.revoke_room_moderator(p_room_id uuid,p_target_user_id uuid)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth
as $$
declare v_owner uuid; v_role text;
begin
 if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 select owner_id into v_owner from public.live_rooms where id=p_room_id for update;
 if v_owner is null then raise exception 'ROOM_NOT_FOUND'; end if;
 if v_owner<>auth.uid() then
   select moderator_role into v_role from public.room_moderators where room_id=p_room_id and user_id=auth.uid();
   if upper(coalesce(v_role,'')) not in ('SUPER_ADMIN','SUPER ADMIN') then raise exception 'HOST_OR_SUPER_ADMIN_REQUIRED'; end if;
   if exists(select 1 from public.room_moderators where room_id=p_room_id and user_id=p_target_user_id) then
     raise exception 'SUPER_ADMIN_CANNOT_REMOVE_ROOM_MODERATOR';
   end if;
 end if;
 delete from public.room_moderators where room_id=p_room_id and user_id=p_target_user_id;
 update public.room_moderator_requests set status='REVOKED',responded_at=now()
 where room_id=p_room_id and target_user_id=p_target_user_id and status in ('PENDING','ACCEPTED');
 return jsonb_build_object('success',true,'role_removed',true);
end;
$$;

grant execute on function public.live_room_user_is_restricted(uuid,uuid) to authenticated;
grant execute on function public.moderate_live_chat_user(uuid,uuid,boolean,text,integer) to authenticated;
grant execute on function public.remove_room_moderator_role(uuid,uuid) to authenticated;
grant execute on function public.moderate_live_room_member(uuid,uuid,text,integer,text) to authenticated;
grant execute on function public.request_room_moderator(uuid,text,text) to authenticated;
grant execute on function public.revoke_room_moderator(uuid,uuid) to authenticated;
