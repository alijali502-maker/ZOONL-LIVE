-- Preserve both host-mute and self-mute state when a guest moves seats.
do $migration$
declare v_def text;
begin
 select pg_get_functiondef('public.room_move_guest_seat(uuid,integer)'::regprocedure) into v_def;
 v_def := replace(v_def,'  v_target_id uuid;',
   '  v_target_id uuid;' || chr(10) || '  v_was_host_muted boolean;' || chr(10) || '  v_was_audio_enabled boolean;');
 v_def := replace(v_def,
   '  if not found then raise exception ''GUEST_NOT_SEATED''; end if;',
   '  if not found then raise exception ''GUEST_NOT_SEATED''; end if;' || chr(10) ||
   '  v_was_host_muted := v_current.is_host_muted;' || chr(10) ||
   '  v_was_audio_enabled := v_current.is_audio_enabled;');
 if position('v_was_host_muted := v_current.is_host_muted;' in v_def)=0 then raise exception 'Seat move mute preservation variables not added'; end if;
 v_def := replace(v_def,
   $old$update public.room_guest_seats set user_id=v_user,seat_status='occupied',
    is_video_enabled=false,is_audio_enabled=true,is_host_muted=false
   where id=v_target_id and seat_status='available' and is_enabled and not is_locked;$old$,
   $new$update public.room_guest_seats set user_id=v_user,
    seat_status=case when v_was_audio_enabled then 'occupied' else 'muted' end,
    is_video_enabled=false,is_audio_enabled=v_was_audio_enabled,is_host_muted=v_was_host_muted
   where id=v_target_id and seat_status='available' and is_enabled and not is_locked;$new$);
 execute v_def;
end;
$migration$;

-- Show PRIME, SVIP and VVIP badges over the avatar in the Audio Room.
do $migration$
declare v_def text;
begin
 select pg_get_functiondef('public.room_audio_seat_snapshot(uuid)'::regprocedure) into v_def;
 v_def := replace(v_def,
   $old$WHEN pt.tier_name ILIKE '%SVIP%' THEN 'SVIP'$old$,
   $new$WHEN pt.tier_name ILIKE '%SVIP%' THEN 'SVIP'
      WHEN pt.tier_name ILIKE 'PRIME %' THEN 'PRIME'$new$);
 v_def := replace(v_def,
   $old$t.tier_name ILIKE '%VVIP%' OR t.tier_name = 'PRIME V'$old$,
   $new$t.tier_name ILIKE '%VVIP%' OR t.tier_name ILIKE 'PRIME %'$new$);
 if position($check$WHEN pt.tier_name ILIKE 'PRIME %' THEN 'PRIME'$check$ in v_def)=0 then
   raise exception 'Prime badge case update did not apply';
 end if;
 execute v_def;
end;
$migration$;