-- Allow a current viewer of an audio room to gift a currently occupied seat.
-- Preserve the existing sender/receiver and wallet validation in the canonical RPC.
do $migration$
declare v_def text;
 v_old text := $old$AND (r.owner_id = p_sender_id OR EXISTS (
             SELECT 1 FROM public.room_guest_seats s
              WHERE s.room_id = r.id AND s.user_id = p_sender_id
                AND s.seat_status IN ('occupied','muted')
           ))
           AND (r.owner_id = p_receiver_id OR EXISTS (
             SELECT 1 FROM public.room_guest_seats s
              WHERE s.room_id = r.id AND s.user_id = p_receiver_id
                AND s.seat_status IN ('occupied','muted')
           ))$old$;
 v_new text := $new$AND (
             r.owner_id = p_sender_id
             OR EXISTS (SELECT 1 FROM public.room_guest_seats s
               WHERE s.room_id=r.id AND s.user_id=p_sender_id
                 AND s.seat_status IN ('occupied','muted'))
             OR EXISTS (SELECT 1 FROM public.live_room_members m
               WHERE m.room_id=r.id AND m.user_id=p_sender_id)
           )
           AND (r.owner_id = p_receiver_id OR EXISTS (
             SELECT 1 FROM public.room_guest_seats s
              WHERE s.room_id = r.id AND s.user_id = p_receiver_id
                AND s.seat_status IN ('occupied','muted')
           ))$new$;
begin
 select pg_get_functiondef('public.zoonl_send_live_gift(uuid,uuid,text,uuid)'::regprocedure) into v_def;
 if position(v_old in v_def)=0 then raise exception 'Audio gift authorization source block not found'; end if;
 execute replace(v_def,v_old,v_new);
end;
$migration$;