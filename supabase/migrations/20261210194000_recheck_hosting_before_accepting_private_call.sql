create or replace function public.zoonl_respond_private_call(p_call_id uuid,p_accept boolean)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_user_id uuid := auth.uid();
  v_call public.private_call_requests%rowtype;
  v_status text;
  v_caller_online boolean := false;
  v_callee_hosting boolean := false;
begin
  if v_user_id is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into v_call
    from public.private_call_requests
    where id=p_call_id and callee_id=v_user_id
    for update;
  if not found then raise exception 'CALL_NOT_FOUND'; end if;
  if v_call.call_status<>'ringing' then
    return jsonb_build_object('call_id',p_call_id,'call_status',v_call.call_status);
  end if;
  if v_call.created_at<now()-interval '45 seconds' then
    update public.private_call_requests set call_status='missed',ended_at=now()
      where id=p_call_id and call_status='ringing';
    return jsonb_build_object('call_id',p_call_id,'call_status','missed');
  end if;

  if p_accept then
    select exists(
      select 1 from public.live_rooms r
      where r.owner_id=v_user_id and r.is_live=true
    ) into v_callee_hosting;

    if v_callee_hosting then
      update public.private_call_requests set call_status='busy_hosting',ended_at=now()
        where id=p_call_id and call_status='ringing';
      v_status := 'busy_hosting';
    else
      select coalesce(p.last_seen_at>now()-interval '90 seconds',false)
        into v_caller_online
        from public.user_public_profiles p
        where p.user_id=v_call.caller_id;
      if not coalesce(v_caller_online,false) then
        update public.private_call_requests set call_status='missed',ended_at=now()
          where id=p_call_id and call_status='ringing';
        v_status := 'missed';
      else
        update public.private_call_requests set call_status='accepted',answered_at=now()
          where id=p_call_id and call_status='ringing';
        v_status := 'accepted';
      end if;
    end if;
  else
    update public.private_call_requests set call_status='rejected',ended_at=now()
      where id=p_call_id and call_status='ringing';
    v_status := 'rejected';
  end if;

  return jsonb_build_object('call_id',p_call_id,'call_status',v_status);
end;
$$;

revoke all on function public.zoonl_respond_private_call(uuid,boolean) from public,anon;
grant execute on function public.zoonl_respond_private_call(uuid,boolean) to authenticated;
