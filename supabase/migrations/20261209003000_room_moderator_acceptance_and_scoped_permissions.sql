create table if not exists public.room_moderator_requests (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.live_rooms(id) on delete cascade,
  requested_by uuid not null references auth.users(id) on delete cascade,
  target_user_id uuid not null references auth.users(id) on delete cascade,
  moderator_role text not null check (moderator_role in ('ADMIN','SUPER_ADMIN')),
  status text not null default 'PENDING' check (status in ('PENDING','ACCEPTED','REJECTED','REVOKED')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  constraint room_moderator_requests_not_self check (requested_by <> target_user_id)
);
create unique index if not exists room_moderator_requests_one_pending
  on public.room_moderator_requests(room_id,target_user_id) where status='PENDING';
alter table public.room_moderator_requests enable row level security;
revoke all on public.room_moderator_requests from anon, authenticated;
grant select on public.room_moderator_requests to authenticated;
drop policy if exists "Room moderator requests visible to participants" on public.room_moderator_requests;
create policy "Room moderator requests visible to participants"
on public.room_moderator_requests for select to authenticated
using (requested_by=auth.uid() or target_user_id=auth.uid());

create or replace function public.request_room_moderator(p_room_id uuid,p_target_zoonl_id text,p_moderator_role text default 'ADMIN')
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth as $$
declare v_target uuid; v_owner uuid; v_request uuid;
begin
 if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 if p_moderator_role not in ('ADMIN','SUPER_ADMIN') then raise exception 'INVALID_ROOM_ROLE'; end if;
 select owner_id into v_owner from public.live_rooms where id=p_room_id;
 if v_owner is distinct from auth.uid() then raise exception 'HOST_ONLY'; end if;
 select user_id into v_target from public.user_public_profiles where zoonl_id=btrim(coalesce(p_target_zoonl_id,'')) limit 1;
 if v_target is null then raise exception 'USER_NOT_FOUND'; end if;
 if v_target=auth.uid() then raise exception 'CANNOT_APPOINT_SELF'; end if;
 if exists(select 1 from public.room_moderators where room_id=p_room_id and user_id=v_target) then raise exception 'ALREADY_ROOM_MODERATOR'; end if;
 insert into public.room_moderator_requests(room_id,requested_by,target_user_id,moderator_role)
 values(p_room_id,auth.uid(),v_target,p_moderator_role) returning id into v_request;
 insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
 values(v_target,'Live Room Admin Invitation',
   'The host invited you as a room '||p_moderator_role||'. Accept or reject this invitation.',
   'room_moderator_request',v_request,false);
 return jsonb_build_object('success',true,'request_id',v_request,'status','PENDING');
end $$;

create or replace function public.respond_room_moderator_request(p_request_id uuid,p_accept boolean)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth as $$
declare v_req public.room_moderator_requests%rowtype;
begin
 if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 select * into v_req from public.room_moderator_requests where id=p_request_id for update;
 if not found then raise exception 'REQUEST_NOT_FOUND'; end if;
 if v_req.target_user_id<>auth.uid() then raise exception 'RECIPIENT_ONLY'; end if;
 if v_req.status<>'PENDING' then raise exception 'REQUEST_ALREADY_HANDLED'; end if;
 update public.room_moderator_requests set status=case when p_accept then 'ACCEPTED' else 'REJECTED' end,responded_at=now() where id=p_request_id;
 if p_accept then
  insert into public.room_moderators(room_id,user_id,moderator_role,appointed_by)
  values(v_req.room_id,v_req.target_user_id,v_req.moderator_role,v_req.requested_by)
  on conflict(room_id,user_id) do update set moderator_role=excluded.moderator_role,appointed_by=excluded.appointed_by;
 end if;
 return jsonb_build_object('success',true,'status',case when p_accept then 'ACCEPTED' else 'REJECTED' end);
end $$;

create or replace function public.revoke_room_moderator(p_room_id uuid,p_target_user_id uuid)
returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth as $$
begin
 if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 if not exists(select 1 from public.live_rooms where id=p_room_id and owner_id=auth.uid()) then raise exception 'HOST_ONLY'; end if;
 delete from public.room_moderators where room_id=p_room_id and user_id=p_target_user_id;
 update public.room_moderator_requests set status='REVOKED',responded_at=now()
 where room_id=p_room_id and target_user_id=p_target_user_id and status='ACCEPTED';
 return jsonb_build_object('success',true,'revoked',true);
end $$;

create or replace function public.moderate_live_chat_user(
 p_room_id uuid,p_target_user_id uuid,p_muted boolean default true,
 p_reason text default '',p_duration_minutes integer default null
) returns jsonb language plpgsql security definer
set search_path=pg_catalog,public,auth,private as $$
declare v_actor uuid:=auth.uid(); v_room public.live_rooms%rowtype; v_room_role text;
 v_global boolean:=false;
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
 if v_room.owner_id is distinct from v_actor and not v_global and v_room_role is null then raise exception 'MODERATE_LIVE_CHAT_PERMISSION_REQUIRED'; end if;
 if v_room_role='ADMIN' and p_duration_minutes is not null then raise exception 'ROOM_ADMIN_CAN_ONLY_MUTE_CHAT'; end if;
 if not exists(select 1 from public.live_room_members where room_id=p_room_id and user_id=p_target_user_id) then raise exception 'TARGET_NOT_IN_ROOM'; end if;
 if p_muted then
  insert into public.live_room_chat_mutes(room_id,muted_user_id,muted_by,reason,expires_at)
  values(p_room_id,p_target_user_id,v_actor,left(coalesce(p_reason,''),240),
   case when p_duration_minutes is null then null else now()+make_interval(mins=>p_duration_minutes) end)
  on conflict(room_id,muted_user_id) do update
  set muted_by=excluded.muted_by,reason=excluded.reason,created_at=now(),expires_at=excluded.expires_at;
 else
  delete from public.live_room_chat_mutes where room_id=p_room_id and muted_user_id=p_target_user_id;
 end if;
 return jsonb_build_object('success',true,'muted',p_muted,'target_user_id',p_target_user_id);
end $$;

revoke all on function public.request_room_moderator(uuid,text,text) from public,anon;
revoke all on function public.respond_room_moderator_request(uuid,boolean) from public,anon;
revoke all on function public.revoke_room_moderator(uuid,uuid) from public,anon;
revoke all on function public.moderate_live_chat_user(uuid,uuid,boolean,text,integer) from public,anon;
grant execute on function public.request_room_moderator(uuid,text,text) to authenticated;
grant execute on function public.respond_room_moderator_request(uuid,boolean) to authenticated;
grant execute on function public.revoke_room_moderator(uuid,uuid) to authenticated;
grant execute on function public.moderate_live_chat_user(uuid,uuid,boolean,text,integer) to authenticated;