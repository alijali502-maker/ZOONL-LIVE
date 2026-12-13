create or replace function public.get_live_host_diamond_balance(p_room_id uuid)
returns bigint
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_host_id uuid;
  v_is_live boolean;
  v_is_private boolean;
  v_is_locked boolean;
  v_balance bigint;
begin
  if auth.uid() is null then
    raise exception 'LOGIN_REQUIRED';
  end if;

  select lr.owner_id, lr.is_live, coalesce(lr.is_private, false), coalesce(lr.is_locked, false)
    into v_host_id, v_is_live, v_is_private, v_is_locked
  from public.live_rooms lr
  where lr.id = p_room_id;

  if not found or not coalesce(v_is_live, false) then
    return null;
  end if;

  if (v_is_private or v_is_locked) and auth.uid() <> v_host_id then
    return null;
  end if;

  select coalesce(w.diamonds, 0)
    into v_balance
  from public.wallets w
  where w.user_id = v_host_id;

  return coalesce(v_balance, 0);
end;
$function$;

revoke all on function public.get_live_host_diamond_balance(uuid) from public, anon;
grant execute on function public.get_live_host_diamond_balance(uuid) to authenticated;
