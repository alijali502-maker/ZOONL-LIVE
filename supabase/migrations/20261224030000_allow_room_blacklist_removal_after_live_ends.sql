-- Allow the host to remove a room blacklist after the live room has ended.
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
 if v_action='KICK' and p_duration_minutes is null then raise exception 'KICK_DURATION_REQUIRED'; end if;
 select * into v_room from public.live_rooms where id=p_room_id for update;
 if not found then raise exception 'ROOM_NOT_FOUND'; end if;
 if v_action<>'UNBLACKLIST' and v_room.is_live is distinct from true then raise exception 'ROOM_NOT_LIVE'; end if;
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
   delete from public.live_room_member_restrictions where room_id=p_room_id and target_user_id=p_target_user_id and restriction_type='BLACKLIST';
   return jsonb_build_object('success',true,'unblacklisted',true);
 end if;
 if not v_is_host then
   if upper(coalesce(v_role,'')) not in ('SUPER_ADMIN','SUPER ADMIN') then raise exception 'SUPER_ADMIN_REQUIRED'; end if;
   if v_actor_tier<1 then raise exception 'SVIP_REQUIRED_FOR_ROOM_MODERATION'; end if;
   if v_target_tier>v_actor_tier or v_target_tier=2 then raise exception 'TARGET_TIER_PROTECTED'; end if;
   if exists(select 1 from public.room_moderators where room_id=p_room_id and user_id=p_target_user_id) then
     raise exception 'HOST_MUST_REMOVE_ADMIN_ROLE_FIRST';
   end if;
 end if;
 if v_action='BLACKLIST' and not v_is_host then raise exception 'HOST_ONLY'; end if;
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
