create or replace function public.room_join_open_guest_seat(
  p_room_id uuid,
  p_seat_number integer
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $function$
declare
  v_user uuid := auth.uid();
  v_room public.live_rooms%rowtype;
  v_existing_seat_id uuid;
  v_seat_id uuid;
begin
  if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_seat_number not between 2 and 8 then raise exception 'INVALID_GUEST_SEAT'; end if;

  select * into v_room
    from public.live_rooms
   where id=p_room_id
   for update;
  if not found or not v_room.is_live or v_room.room_type <> 'audio' then
    raise exception 'AUDIO_ROOM_NOT_LIVE';
  end if;
  if not v_room.guest_plus_open or v_room.guest_call_open then
    raise exception 'OPEN_SEATS_NOT_AVAILABLE';
  end if;
  if v_room.owner_id = v_user then
    raise exception 'HOST_CANNOT_JOIN_OWN_GUEST_SEAT';
  end if;

  if exists (
    select 1 from public.room_guest_seats
     where room_id=p_room_id
       and seat_number=p_seat_number
       and seat_status not in ('available')
       and user_id is distinct from v_user
  ) then
    raise exception 'GUEST_SEAT_NOT_AVAILABLE';
  end if;

  select id into v_existing_seat_id
    from public.room_guest_seats
   where room_id=p_room_id
     and user_id=v_user
     and seat_status in ('occupied','muted')
   for update;

  if v_existing_seat_id is not null then
    update public.room_guest_seats
       set user_id=null,
           seat_status='available',
           is_video_enabled=false,
           is_audio_enabled=false
     where id=v_existing_seat_id;
  end if;

  insert into public.room_guest_seats
    (room_id,seat_number,user_id,seat_status,is_video_enabled,is_audio_enabled)
  values
    (p_room_id,p_seat_number,v_user,'occupied',false,true)
  on conflict (room_id,seat_number) do update
    set user_id=excluded.user_id,
        seat_status='occupied',
        is_video_enabled=false,
        is_audio_enabled=true
    where public.room_guest_seats.seat_status='available'
       or public.room_guest_seats.user_id=v_user
  returning id into v_seat_id;

  if v_seat_id is null then
    raise exception 'GUEST_SEAT_NOT_AVAILABLE';
  end if;
  return v_seat_id;
end;
$function$;

grant execute on function public.room_join_open_guest_seat(uuid,integer) to authenticated;
