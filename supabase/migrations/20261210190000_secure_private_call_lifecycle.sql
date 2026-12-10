alter table public.private_call_requests
  drop constraint if exists private_call_requests_call_status_check;

alter table public.private_call_requests
  add constraint private_call_requests_call_status_check
  check (call_status in (
    'ringing','accepted','rejected','missed','ended','cancelled',
    'unreachable','busy_hosting','busy'
  ));

create index if not exists private_call_requests_active_participants_idx
  on public.private_call_requests (caller_id, callee_id, created_at desc)
  where call_status in ('ringing','accepted');

create or replace function public.notify_private_call_inbox()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if new.call_status <> 'ringing' then
    return new;
  end if;

  insert into public.user_notifications(
    user_id,title,body,notification_type,related_id,is_read
  ) values (
    new.callee_id,
    case when new.call_type='video' then 'Incoming Video Call' else 'Incoming Audio Call' end,
    'A friend is calling you. Open ZOONL LIVE to answer.',
    'private_call',new.id,false
  );

  insert into public.user_notifications(
    user_id,title,body,notification_type,related_id,is_read
  ) values (
    new.caller_id,
    case when new.call_type='video' then 'Outgoing Video Call' else 'Outgoing Audio Call' end,
    'Calling request sent. Waiting for the recipient to answer.',
    'private_call_outgoing',new.id,false
  );

  return new;
end;
$$;

create or replace function public.zoonl_start_private_call(
  p_callee_id uuid,
  p_call_type text
) returns jsonb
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
  if p_callee_id is null or p_callee_id = v_caller_id then
    raise exception 'INVALID_CALL_RECIPIENT';
  end if;
  if p_call_type not in ('audio','video') then raise exception 'INVALID_CALL_TYPE'; end if;

  if not exists (
    select 1 from public.friendships f
    where f.user_one = least(v_caller_id,p_callee_id)
      and f.user_two = greatest(v_caller_id,p_callee_id)
  ) then raise exception 'FRIENDS_ONLY'; end if;

  if exists (
    select 1 from public.user_blocks b
    where (b.blocker_id=v_caller_id and b.blocked_id=p_callee_id)
       or (b.blocker_id=p_callee_id and b.blocked_id=v_caller_id)
  ) then raise exception 'CALL_BLOCKED'; end if;

  select coalesce(
    (p.is_online and p.last_seen_at > now() - interval '90 seconds'), false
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
        where c.call_status in ('ringing','accepted')
          and (
            c.caller_id in (v_caller_id,p_callee_id)
            or c.callee_id in (v_caller_id,p_callee_id)
          )
          and c.created_at > now() - interval '2 hours'
      ) into v_busy;
      v_status := case when v_busy then 'busy' else 'ringing' end;
    end if;
  end if;

  insert into public.private_call_requests(
    caller_id,callee_id,call_status,call_type,livekit_room
  ) values (
    v_caller_id,p_callee_id,v_status,p_call_type,v_room
  ) returning id into v_call_id;

  return jsonb_build_object(
    'call_id',v_call_id,
    'call_status',v_status,
    'call_type',p_call_type,
    'livekit_room',v_room
  );
end;
$$;

create or replace function public.zoonl_respond_private_call(
  p_call_id uuid,
  p_accept boolean
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_user_id uuid := auth.uid();
  v_call public.private_call_requests%rowtype;
  v_status text;
  v_caller_online boolean := false;
begin
  if v_user_id is null then raise exception 'LOGIN_REQUIRED'; end if;

  select * into v_call
  from public.private_call_requests
  where id=p_call_id and callee_id=v_user_id
  for update;

  if not found then raise exception 'CALL_NOT_FOUND'; end if;
  if v_call.call_status <> 'ringing' then
    return jsonb_build_object('call_id',p_call_id,'call_status',v_call.call_status);
  end if;

  if v_call.created_at < now() - interval '45 seconds' then
    update public.private_call_requests
      set call_status='missed',ended_at=now()
      where id=p_call_id and call_status='ringing';
    return jsonb_build_object('call_id',p_call_id,'call_status','missed');
  end if;

  if p_accept then
    select coalesce(
      (p.is_online and p.last_seen_at > now() - interval '90 seconds'), false
    ) into v_caller_online
    from public.user_presence p
    where p.user_id=v_call.caller_id;

    if not coalesce(v_caller_online,false) then
      update public.private_call_requests
        set call_status='missed',ended_at=now()
        where id=p_call_id and call_status='ringing';
      v_status := 'missed';
    else
      update public.private_call_requests
        set call_status='accepted',answered_at=now()
        where id=p_call_id and call_status='ringing';
      v_status := 'accepted';
    end if;
  else
    update public.private_call_requests
      set call_status='rejected',ended_at=now()
      where id=p_call_id and call_status='ringing';
    v_status := 'rejected';
  end if;

  return jsonb_build_object('call_id',p_call_id,'call_status',v_status);
end;
$$;

create or replace function public.zoonl_finish_private_call(
  p_call_id uuid,
  p_final_status text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_user_id uuid := auth.uid();
  v_call public.private_call_requests%rowtype;
  v_status text;
begin
  if v_user_id is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_final_status not in ('cancelled','missed','ended') then
    raise exception 'INVALID_FINAL_CALL_STATUS';
  end if;

  select * into v_call
  from public.private_call_requests
  where id=p_call_id
    and (caller_id=v_user_id or callee_id=v_user_id)
  for update;

  if not found then raise exception 'CALL_NOT_FOUND'; end if;

  if v_call.call_status='ringing' then
    if v_user_id <> v_call.caller_id or p_final_status not in ('cancelled','missed') then
      raise exception 'CALL_ACTION_NOT_ALLOWED';
    end if;
    v_status := p_final_status;
  elsif v_call.call_status='accepted' then
    if p_final_status <> 'ended' then raise exception 'CALL_ACTION_NOT_ALLOWED'; end if;
    v_status := 'ended';
  else
    return jsonb_build_object('call_id',p_call_id,'call_status',v_call.call_status);
  end if;

  update public.private_call_requests
    set call_status=v_status,ended_at=now()
    where id=p_call_id;

  return jsonb_build_object('call_id',p_call_id,'call_status',v_status);
end;
$$;

drop policy if exists private_call_requests_insert_friend on public.private_call_requests;
drop policy if exists private_call_requests_update_participants on public.private_call_requests;

revoke all on function public.zoonl_start_private_call(uuid,text) from public, anon;
revoke all on function public.zoonl_respond_private_call(uuid,boolean) from public, anon;
revoke all on function public.zoonl_finish_private_call(uuid,text) from public, anon;

grant execute on function public.zoonl_start_private_call(uuid,text) to authenticated;
grant execute on function public.zoonl_respond_private_call(uuid,boolean) to authenticated;
grant execute on function public.zoonl_finish_private_call(uuid,text) to authenticated;
