-- Compatibility guard: audio call requests use a valid placeholder (2..8)
-- while the actual seat is allocated atomically at host acceptance.
do $migration$
declare v_def text;
begin
 select pg_get_functiondef('public.room_request_guest_call(uuid,integer)'::regprocedure) into v_def;
 if position('v_seat_number := 2;' in v_def)>0 then
   return;
 end if;
 if position('v_seat_number := 0;' in v_def)=0 then
   raise exception 'Audio placeholder assignment not found';
 end if;
 execute replace(v_def,'v_seat_number := 0;','v_seat_number := 2;');
end;
$migration$;