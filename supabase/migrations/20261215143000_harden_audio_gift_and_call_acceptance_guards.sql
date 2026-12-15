-- Preserve accepted-invite gifting for private audio rooms and avoid duplicate seat assignment.
do $migration$
declare v_def text;
begin
 select pg_get_functiondef('public.zoonl_send_live_gift(uuid,uuid,text,uuid)'::regprocedure) into v_def;
 v_def := replace(v_def,
   $old$OR EXISTS (SELECT 1 FROM public.live_room_members m
               WHERE m.room_id=r.id AND m.user_id=p_sender_id)
             OR NOT r.is_private$old$,
   $new$OR EXISTS (SELECT 1 FROM public.live_room_members m
               WHERE m.room_id=r.id AND m.user_id=p_sender_id)
             OR EXISTS (SELECT 1 FROM public.private_room_invites i
               WHERE i.room_id=r.id AND i.invitee_id=p_sender_id AND i.invite_status='accepted')
             OR NOT r.is_private$new$);
 if position('i.invite_status=''accepted''' in v_def)=0 then raise exception 'Private audio viewer gift permission was not applied'; end if;
 execute v_def;
end;
$migration$;

do $migration$
declare v_def text;
begin
 select pg_get_functiondef('public.room_respond_guest_call(uuid,boolean)'::regprocedure) into v_def;
 v_def := replace(v_def,
   '  if not p_accept then',
   '  if p_accept and exists(select 1 from public.room_guest_seats where room_id=v_request.room_id and user_id=v_request.requester_id and seat_status in (''occupied'',''muted'')) then' || chr(10) ||
   '    update public.room_guest_call_requests set request_status=''cancelled'',responded_at=now() where id=p_request_id;' || chr(10) ||
   '    return null;' || chr(10) ||
   '  end if;' || chr(10) ||
   '  if not p_accept then');
 if position('requester_id and seat_status' in v_def)=0 then raise exception 'Duplicate seat acceptance guard was not applied'; end if;
 execute v_def;
end;
$migration$;