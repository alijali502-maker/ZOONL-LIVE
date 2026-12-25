-- Public audio room viewers can gift any occupied seat; private rooms still require membership/invitation.
do $migration$
declare v_def text;
begin
 select pg_get_functiondef('public.zoonl_send_live_gift(uuid,uuid,text,uuid)'::regprocedure) into v_def;
 v_def := replace(v_def,
   $old$OR EXISTS (SELECT 1 FROM public.live_room_members m
               WHERE m.room_id=r.id AND m.user_id=p_sender_id)$old$,
   $new$OR EXISTS (SELECT 1 FROM public.live_room_members m
               WHERE m.room_id=r.id AND m.user_id=p_sender_id)
             OR NOT r.is_private$new$);
 if position('OR NOT r.is_private' in v_def)=0 then raise exception 'Public audio viewer gift permission was not applied'; end if;
 execute v_def;
end;
$migration$;