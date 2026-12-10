create or replace function public.zoonl_start_private_call(p_callee_id uuid,p_call_type text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_caller_id uuid := auth.uid();
  v_online boolean := false;
  v_hosting boolean := false;
  v_busy boolean := false;
  v_call_id uuid;
  v_room text := 'zoonl-private-' || replace(gen_random_uuid()::text, '-', '');
  v_status text;
begin
  if v_caller_id is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_callee_id is null or p_callee_id=v_caller_id then raise exception 'INVALID_CALL_RECIPIENT'; end if;
  if p_call_type not in ('audio','video') then raise exception 'INVALID_CALL_TYPE'; end if;

  if not exists(
    select 1 from public.friendships f
    where f.user_one=least(v_caller_id,p_callee_id)
      and f.user_two=greatest(v_caller_id,p_callee_id)
  ) then raise exception 'FRIENDS_ONLY'; end if;

  if exists(
    select 1 from public.user_blocks b
    where (b.blocker_id=v_caller_id and b.blocked_id=p_callee_id)
       or (b.blocker_id=p_callee_id and b.blocked_id=v_caller_id)
  ) then raise exception 'CALL_BLOCKED'; end if;

  -- Lock both participants in a stable order so two simultaneous call attempts
  -- cannot both pass the busy check.
  perform pg_advisory_xact_lock(hashtextextended(least(v_caller_id,p_callee_id)::text,0));
  perform pg_advisory_xact_lock(hashtextextended(greatest(v_caller_id,p_callee_id)::text,0));

  -- A caller that closed the app cannot leave an old ringing row blocking future calls.
  update public.private_call_requests
    set call_status='missed',ended_at=now()
    where call_status='ringing'
      and created_at<=now()-interval '45 seconds'
      and (caller_id in (v_caller_id,p_callee_id) or callee_id in (v_caller_id,p_callee_id));

  select coalesce(
    (p.is_online and p.last_seen_at>now()-interval '90 seconds'),false
  ) into v_online
  from public.user_presence p
  where p.user_id=p_callee_id;

  if not coalesce(v_online,false) then
    v_status := 'unreachable';
  else
    select exists(
      select 1 from public.live_rooms r
      where r.owner_id=p_callee_id and r.is_live=true
    ) into v_hosting;

    if v_hosting then
      v_status := 'busy_hosting';
    else
      select exists(
        select 1 from public.private_call_requests c
        where (
          (c.call_status='ringing' and c.created_at>now()-interval '45 seconds')
          or (c.call_status='accepted' and c.created_at>now()-interval '2 hours')
        )
        and (c.caller_id in (v_caller_id,p_callee_id)
          or c.callee_id in (v_caller_id,p_callee_id))
      ) into v_busy;
      v_status := case when v_busy then 'busy' else 'ringing' end;
    end if;
  end if;

  insert into public.private_call_requests(
    caller_id,callee_id,call_status,call_type,livekit_room
  ) values(v_caller_id,p_callee_id,v_status,p_call_type,v_room)
  returning id into v_call_id;

  return jsonb_build_object(
    'call_id',v_call_id,
    'call_status',v_status,
    'call_type',p_call_type,
    'livekit_room',v_room
  );
end;
$$;

revoke all on function public.zoonl_start_private_call(uuid,text) from public,anon;
grant execute on function public.zoonl_start_private_call(uuid,text) to authenticated;
