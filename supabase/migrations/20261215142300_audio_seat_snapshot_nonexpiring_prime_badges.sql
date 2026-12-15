-- Keep non-expiring Prime memberships visible on Audio Room seat badges.
do $migration$
declare v_def text;
begin
 select pg_get_functiondef('public.room_audio_seat_snapshot(uuid)'::regprocedure) into v_def;
 if position('AND m.is_active AND m.expires_at > now()' in v_def)=0 then
   raise exception 'Expected prime membership expiry predicate was not found';
 end if;
 execute replace(v_def,'AND m.is_active AND m.expires_at > now()',
   'AND m.is_active AND (m.expires_at IS NULL OR m.expires_at > now())');
end;
$migration$;