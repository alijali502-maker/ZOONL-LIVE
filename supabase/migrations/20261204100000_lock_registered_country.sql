alter table public.profiles
  add column if not exists country_code text,
  add column if not exists calling_code text;

create index if not exists profiles_country_code_idx
  on public.profiles (country_code);

create or replace function public.zoonl_lock_registered_country()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  -- The first detected country is permanent. A later profile edit or client
  -- request cannot move an existing account into another country.
  if old.country is not null and old.country <> '' then
    new.country := old.country;
  end if;
  new.country_code := coalesce(nullif(old.country_code, ''), new.country_code);
  new.calling_code := coalesce(nullif(old.calling_code, ''), new.calling_code);
  return new;
end;
$function$;

drop trigger if exists trg_zoonl_lock_registered_country on public.profiles;
create trigger trg_zoonl_lock_registered_country
before update of country, country_code, calling_code
on public.profiles
for each row
execute function public.zoonl_lock_registered_country();

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_dob date;
begin
  if coalesce(new.raw_user_meta_data ->> 'date_of_birth','') ~ '^\d{4}-\d{2}-\d{2}$' then
    begin
      v_dob := (new.raw_user_meta_data ->> 'date_of_birth')::date;
    exception when others then
      v_dob := null;
    end;
  end if;

  insert into public.profiles
    (id, username, display_name, country, country_code, calling_code, gender, date_of_birth)
  values (
    new.id,
    nullif(new.raw_user_meta_data ->> 'username', ''),
    nullif(new.raw_user_meta_data ->> 'display_name', ''),
    nullif(new.raw_user_meta_data ->> 'country', ''),
    nullif(new.raw_user_meta_data ->> 'country_code', ''),
    nullif(new.raw_user_meta_data ->> 'calling_code', ''),
    case when new.raw_user_meta_data ->> 'gender' in ('Male','Female')
         then new.raw_user_meta_data ->> 'gender' else null end,
    v_dob
  )
  on conflict (id) do update
    set display_name = coalesce(public.profiles.display_name, excluded.display_name),
        country = coalesce(public.profiles.country, excluded.country),
        country_code = coalesce(public.profiles.country_code, excluded.country_code),
        calling_code = coalesce(public.profiles.calling_code, excluded.calling_code),
        gender = coalesce(public.profiles.gender, excluded.gender),
        date_of_birth = coalesce(public.profiles.date_of_birth, excluded.date_of_birth);

  insert into public.wallets (user_id)
  values (new.id)
  on conflict (user_id) do nothing;

  insert into public.user_public_profiles (user_id, zoonl_id, username, bio)
  values (
    new.id,
    nextval('public.zoonl_numeric_id_seq'::regclass)::text,
    'user_' || left(replace(new.id::text, '-', ''), 12),
    ''
  )
  on conflict (user_id) do nothing;

  perform private.activate_zoonl_new_user_trial(new.id);
  return new;
end;
$function$;
