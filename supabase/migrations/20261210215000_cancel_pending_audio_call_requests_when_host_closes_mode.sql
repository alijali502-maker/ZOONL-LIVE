create or replace function public.room_set_guest_join_modes(
  p_room_id uuid,
  p_call_open boolean,
  p_plus_open boolean
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $function$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
  if coalesce(p_call_open,false) and coalesce(p_plus_open,false) then
    raise exception 'GUEST_JOIN_MODES_ARE_EXCLUSIVE';
  end if;
  update public.live_rooms
     set guest_call_open = coalesce(p_call_open,false),
         guest_plus_open = coalesce(p_plus_open,false)
   where id = p_room_id
     and owner_id = v_user
     and is_live = true
     and room_type = 'audio';
  if not found then raise exception 'HOST_ONLY_OR_AUDIO_ROOM_NOT_LIVE'; end if;

  if not coalesce(p_call_open,false) then
    update public.room_guest_call_requests
       set request_status='cancelled', responded_at=now()
     where room_id=p_room_id and request_status='pending';
  end if;
  return true;
end;
$function$;

grant execute on function public.room_set_guest_join_modes(uuid,boolean,boolean) to authenticated;
