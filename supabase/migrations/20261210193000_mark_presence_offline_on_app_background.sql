create or replace function public.set_zoonl_presence_offline()
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_seen_at timestamptz := now() - interval '2 minutes';
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;
  update public.user_public_profiles
     set last_seen_at = v_seen_at
   where user_id = v_user_id;
  return v_seen_at;
end;
$$;

revoke all on function public.set_zoonl_presence_offline() from public, anon;
grant execute on function public.set_zoonl_presence_offline() to authenticated;
