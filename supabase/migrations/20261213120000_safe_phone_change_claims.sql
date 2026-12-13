create table if not exists public.zoonl_phone_change_claims (
  phone text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);

alter table public.zoonl_phone_change_claims enable row level security;
revoke all on table public.zoonl_phone_change_claims from public, anon, authenticated;

create or replace function public.zoonl_prepare_phone_change(p_phone text)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_claimed boolean := false;
begin
  if v_user_id is null then
    raise exception 'LOGIN_REQUIRED';
  end if;

  if p_phone is null
     or length(p_phone) < 8
     or length(p_phone) > 16
     or p_phone !~ '^\+[1-9][0-9]+$' then
    raise exception 'INVALID_PHONE_FORMAT';
  end if;

  if exists (
    select 1
    from auth.users u
    where u.phone = p_phone
      and u.id <> v_user_id
  ) then
    raise exception 'PHONE_ALREADY_IN_USE';
  end if;

  delete from public.zoonl_phone_change_claims c
  where c.expires_at <= now();

  insert into public.zoonl_phone_change_claims as claims
    (phone, user_id, expires_at)
  values
    (p_phone, v_user_id, now() + interval '1 hour')
  on conflict (phone) do update
    set user_id = excluded.user_id,
        expires_at = excluded.expires_at
    where claims.user_id = v_user_id
       or claims.expires_at <= now()
  returning true into v_claimed;

  if not coalesce(v_claimed, false) then
    raise exception 'PHONE_CHANGE_IN_PROGRESS';
  end if;

  update auth.users u
  set phone_change = null,
      phone_change_sent_at = null
  where u.phone_change = p_phone
    and u.phone_confirmed_at is null
    and (
      u.phone_change_sent_at is null
      or u.phone_change_sent_at < now() - interval '1 hour'
    );

  if exists (
    select 1
    from auth.users u
    where u.phone_change = p_phone
      and u.id <> v_user_id
      and u.phone_confirmed_at is null
      and u.phone_change_sent_at >= now() - interval '1 hour'
  ) then
    delete from public.zoonl_phone_change_claims c
    where c.phone = p_phone
      and c.user_id = v_user_id;
    raise exception 'PHONE_CHANGE_PENDING';
  end if;
end;
$function$;

create or replace function public.zoonl_finish_phone_change(p_phone text)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'LOGIN_REQUIRED';
  end if;

  delete from public.zoonl_phone_change_claims c
  where c.phone = p_phone
    and c.user_id = v_user_id;
end;
$function$;

revoke all on function public.zoonl_prepare_phone_change(text) from public, anon;
revoke all on function public.zoonl_finish_phone_change(text) from public, anon;
grant execute on function public.zoonl_prepare_phone_change(text) to authenticated;
grant execute on function public.zoonl_finish_phone_change(text) to authenticated;
