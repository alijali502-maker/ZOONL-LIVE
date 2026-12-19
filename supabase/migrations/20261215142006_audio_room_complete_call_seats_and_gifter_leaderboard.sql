-- Audio room call acceptance ordering, guest seat moves and room gifter leaderboard.
create or replace function public.room_request_guest_call(p_room_id uuid, p_seat_number integer)
returns uuid language plpgsql security definer
set search_path to 'pg_catalog','public','auth'
as $function$
declare v_user uuid:=auth.uid(); v_room public.live_rooms%rowtype; v_request uuid; v_seat_number integer;
begin
 if public.is_zoonl_user_restricted(auth.uid()) then raise exception 'ACCOUNT_RESTRICTED'; end if;
 if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
 select * into v_room from public.live_rooms where id=p_room_id for update;
 if not found or not v_room.is_live or v_room.room_type not in ('audio','video') then raise exception 'ROOM_NOT_LIVE'; end if;
 if v_room.owner_id=v_user then raise exception 'HOST_CANNOT_REQUEST_OWN_SEAT'; end if;
 if not coalesce(v_room.guest_call_open,false) then raise exception 'CALL_REQUESTS_CLOSED'; end if;
 if exists(select 1 from public.room_guest_seats where room_id=p_room_id and user_id=v_user and seat_status in ('occupied','muted')) then raise exception 'GUEST_ALREADY_IN_ROOM'; end if;
 update public.room_guest_call_requests set request_status='expired',responded_at=now()
  where room_id=p_room_id and request_status='pending' and expires_at<=now();
 if exists(select 1 from public.room_guest_call_requests where room_id=p_room_id and requester_id=v_user and request_status='pending') then raise exception 'GUEST_CALL_REQUEST_ALREADY_PENDING'; end if;
 if v_room.room_type='video' then
   insert into public.room_guest_seats(room_id,seat_number,seat_status,is_enabled,is_locked)
   select p_room_id,n,'available',true,false from generate_series(1,4) n
   on conflict(room_id,seat_number) do nothing;
   select s.seat_number into v_seat_number from public.room_guest_seats s
    where s.room_id=p_room_id and s.seat_number between 1 and 4
      and s.seat_status='available' and s.is_enabled and not s.is_locked
      and not exists(select 1 from public.room_guest_call_requests r
        where r.room_id=p_room_id and r.seat_number=s.seat_number and r.request_status='pending' and r.expires_at>now())
      and not exists(select 1 from public.room_guest_invitations i
        where i.room_id=p_room_id and i.seat_number=s.seat_number and i.invite_status='pending' and i.expires_at>now())
    order by s.seat_number limit 1;
   if v_seat_number is null then raise exception 'VIDEO_CALL_FULL'; end if;
 else
   -- Audio seat assignment is deferred until the host accepts the call.
   v_seat_number:=2;
 end if;
 insert into public.room_guest_call_requests(room_id,requester_id,host_id,seat_number)
 values(p_room_id,v_user,v_room.owner_id,v_seat_number) returning id into v_request;
 return v_request;
end;
$function$;

create or replace function public.room_respond_guest_call(p_request_id uuid,p_accept boolean)
returns uuid language plpgsql security definer
set search_path to 'pg_catalog','public','auth'
as $function$
declare v_user uuid:=auth.uid(); v_request public.room_guest_call_requests%rowtype;
 v_room public.live_rooms%rowtype; v_seat_id uuid; v_seat_number integer;
begin
 if public.is_zoonl_user_restricted(auth.uid()) then raise exception 'ACCOUNT_RESTRICTED'; end if;
 if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
 select * into v_request from public.room_guest_call_requests
  where id=p_request_id and host_id=v_user and request_status='pending' for update;
 if not found then raise exception 'GUEST_CALL_REQUEST_NOT_AVAILABLE'; end if;
 if v_request.expires_at<=now() then
  update public.room_guest_call_requests set request_status='expired',responded_at=now() where id=p_request_id; return null;
 end if;
 select * into v_room from public.live_rooms where id=v_request.room_id for update;
 if not found or not v_room.is_live or v_room.owner_id<>v_user or v_room.room_type not in ('audio','video') then
  update public.room_guest_call_requests set request_status='cancelled',responded_at=now() where id=p_request_id; return null;
 end if;
 if not p_accept then
  update public.room_guest_call_requests set request_status='rejected',responded_at=now() where id=p_request_id; return null;
 end if;
 if v_room.room_type='video' then
  if v_request.seat_number not between 1 and 4 then raise exception 'VIDEO_CALL_FULL'; end if;
  insert into public.room_guest_seats(room_id,seat_number,user_id,seat_status,is_video_enabled,is_audio_enabled,is_enabled,is_locked)
  values(v_request.room_id,v_request.seat_number,v_request.requester_id,'occupied',true,true,true,false)
  on conflict(room_id,seat_number) do update set user_id=excluded.user_id,seat_status='occupied',
    is_video_enabled=true,is_audio_enabled=true
    where public.room_guest_seats.seat_status='available'
      and public.room_guest_seats.is_enabled and not public.room_guest_seats.is_locked
  returning id into v_seat_id;
 else
  select s.seat_number into v_seat_number from public.room_guest_seats s
   where s.room_id=v_request.room_id and s.seat_number between 1 and 12
     and s.seat_number<=v_room.audio_seat_capacity
     and s.seat_number<>v_room.audio_host_seat_number
     and s.seat_status='available' and s.is_enabled and not s.is_locked
   order by s.seat_number limit 1 for update;
  if v_seat_number is null and v_room.audio_partner_seats_enabled then
   select s.seat_number into v_seat_number from public.room_guest_seats s
    where s.room_id=v_request.room_id and s.seat_number in (13,14)
      and s.seat_status='available' and s.is_enabled and not s.is_locked
    order by s.seat_number limit 1 for update;
  end if;
  if v_seat_number is null then raise exception 'AUDIO_ROOM_FULL'; end if;
  insert into public.room_guest_seats(room_id,seat_number,user_id,seat_status,is_video_enabled,is_audio_enabled,is_enabled,is_locked)
  values(v_request.room_id,v_seat_number,v_request.requester_id,'occupied',false,true,true,false)
  on conflict(room_id,seat_number) do update set user_id=excluded.user_id,seat_status='occupied',
    is_video_enabled=false,is_audio_enabled=true
    where public.room_guest_seats.seat_status='available'
      and public.room_guest_seats.is_enabled and not public.room_guest_seats.is_locked
  returning id into v_seat_id;
 end if;
 if v_seat_id is null then raise exception 'GUEST_SEAT_NOT_AVAILABLE'; end if;
 update public.room_guest_call_requests set request_status='accepted',responded_at=now() where id=p_request_id;
 return v_seat_id;
end;
$function$;

create or replace function public.room_move_guest_seat(p_room_id uuid,p_seat_number integer)
returns uuid language plpgsql security definer
set search_path to 'pg_catalog','public','auth'
as $function$
declare v_user uuid:=auth.uid(); v_room public.live_rooms%rowtype;
 v_current public.room_guest_seats%rowtype; v_target_id uuid;
begin
 if public.is_zoonl_user_restricted(auth.uid()) then raise exception 'ACCOUNT_RESTRICTED'; end if;
 if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
 select * into v_room from public.live_rooms where id=p_room_id for update;
 if not found or not v_room.is_live or v_room.room_type<>'audio' then raise exception 'AUDIO_ROOM_NOT_LIVE'; end if;
 if v_room.owner_id=v_user then raise exception 'HOST_SEAT_CANNOT_MOVE'; end if;
 select * into v_current from public.room_guest_seats
  where room_id=p_room_id and user_id=v_user and seat_status in ('occupied','muted') for update;
 if not found then raise exception 'GUEST_NOT_SEATED'; end if;
 if p_seat_number=v_current.seat_number then return v_current.id; end if;
 if p_seat_number<1 or p_seat_number>14
   or (p_seat_number between 1 and 12 and p_seat_number>v_room.audio_seat_capacity)
   or (p_seat_number between 13 and 14 and not v_room.audio_partner_seats_enabled)
   or p_seat_number=v_room.audio_host_seat_number then raise exception 'INVALID_GUEST_SEAT'; end if;
 select id into v_target_id from public.room_guest_seats
  where room_id=p_room_id and seat_number=p_seat_number
    and seat_status='available' and is_enabled and not is_locked for update;
 if v_target_id is null then raise exception 'TARGET_SEAT_NOT_AVAILABLE'; end if;
 update public.room_guest_seats set user_id=null,seat_status='available',
  is_video_enabled=false,is_audio_enabled=true,is_host_muted=false,
  seat_emoji_id=null,seat_emoji_updated_at=null where id=v_current.id;
 update public.room_guest_seats set user_id=v_user,seat_status='occupied',
  is_video_enabled=false,is_audio_enabled=true,is_host_muted=false
  where id=v_target_id and seat_status='available' and is_enabled and not is_locked;
 if not found then raise exception 'TARGET_SEAT_NOT_AVAILABLE'; end if;
 return v_target_id;
end;
$function$;

create or replace function public.room_top_gifters(p_room_id uuid,p_period text default 'daily')
returns table(rank integer,user_id uuid,display_name text,avatar_url text,zoonl_id text,total_coins bigint)
language plpgsql stable security definer
set search_path to 'pg_catalog','public','auth'
as $function$
declare v_user uuid:=auth.uid(); v_start timestamptz;
begin
 if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
 if not exists(select 1 from public.live_rooms r where r.id=p_room_id and r.is_live) then raise exception 'ROOM_NOT_LIVE'; end if;
 if p_period not in ('daily','weekly','monthly','all_time') then raise exception 'INVALID_GIFTER_PERIOD'; end if;
 if p_period='daily' then v_start:=date_trunc('day',now() at time zone 'UTC') at time zone 'UTC';
 elsif p_period='weekly' then v_start:=date_trunc('week',now() at time zone 'UTC') at time zone 'UTC';
 elsif p_period='monthly' then v_start:=date_trunc('month',now() at time zone 'UTC') at time zone 'UTC';
 else v_start:=null; end if;
 return query
 with totals as (
  select t.sender_id,sum(t.coins_spent)::bigint coins from public.zoonl_live_gift_transactions t
   where t.room_id=p_room_id and t.status='ZOONL_LIVE_COMPLETED'
    and (v_start is null or t.created_at>=v_start) group by t.sender_id
 ), ranked as (
  select row_number() over(order by totals.coins desc,totals.sender_id)::integer pos,
   totals.sender_id,totals.coins from totals
 )
 select ranked.pos,ranked.sender_id,
  coalesce(nullif(pp.display_name,''),nullif(pp.username,''),'ZOONL User'),
  pp.avatar_url,pp.zoonl_id,ranked.coins
 from ranked left join public.user_public_profiles pp on pp.user_id=ranked.sender_id
 order by ranked.pos limit 8;
end;
$function$;

revoke all on function public.room_request_guest_call(uuid,integer) from public;
revoke all on function public.room_respond_guest_call(uuid,boolean) from public;
revoke all on function public.room_move_guest_seat(uuid,integer) from public;
revoke all on function public.room_top_gifters(uuid,text) from public;
grant execute on function public.room_request_guest_call(uuid,integer) to authenticated;
grant execute on function public.room_respond_guest_call(uuid,boolean) to authenticated;
grant execute on function public.room_move_guest_seat(uuid,integer) to authenticated;
grant execute on function public.room_top_gifters(uuid,text) to authenticated;