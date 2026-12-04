create or replace function public.zoonl_complete_profile(
  p_display_name text,
  p_country text,
  p_country_code text,
  p_calling_code text,
  p_gender text,
  p_date_of_birth date
)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if nullif(trim(coalesce(p_display_name, '')), '') is null then
    raise exception 'Display name is required' using errcode = '22023';
  end if;
  if p_gender not in ('Male', 'Female') then
    raise exception 'Invalid gender' using errcode = '22023';
  end if;
  if p_date_of_birth is null or p_date_of_birth > current_date then
    raise exception 'Valid date of birth is required' using errcode = '22023';
  end if;

  update public.profiles
  set display_name = trim(p_display_name),
      country = coalesce(nullif(country, ''), nullif(trim(coalesce(p_country, '')), '')),
      country_code = coalesce(nullif(country_code, ''), nullif(trim(coalesce(p_country_code, '')), '')),
      calling_code = coalesce(nullif(calling_code, ''), nullif(trim(coalesce(p_calling_code, '')), '')),
      gender = coalesce(gender, p_gender),
      date_of_birth = coalesce(date_of_birth, p_date_of_birth)
  where id = v_user_id;

  if not found then
    raise exception 'Profile record not found' using errcode = 'P0002';
  end if;
end;
$function$;

revoke all on function public.zoonl_complete_profile(text,text,text,text,text,date) from public, anon;
grant execute on function public.zoonl_complete_profile(text,text,text,text,text,date) to authenticated;
