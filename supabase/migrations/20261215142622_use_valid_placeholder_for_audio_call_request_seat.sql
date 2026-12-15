-- room_guest_call_requests enforces seat_number 2..8.
-- Audio uses a valid placeholder until host acceptance atomically chooses the real seat.
do $migration$
declare v_def text;
begin
 select pg_get_functiondef('public.room_request_guest_call(uuid,integer)'::regprocedure) into v_def;
 if position('v_seat_number := 0;' in v_def)=0 then raise exception 'Audio placeholder assignment not found'; end if;
 execute replace(v_def,'v_seat_number := 0;','v_seat_number := 2;');
end;
$migration$;