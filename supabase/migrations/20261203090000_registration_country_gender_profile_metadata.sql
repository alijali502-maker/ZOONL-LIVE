alter table public.profiles
  add column if not exists gender text,
  add column if not exists date_of_birth date;

alter table public.profiles
  drop constraint if exists profiles_gender_allowed;
alter table public.profiles
  add constraint profiles_gender_allowed
  check (gender is null or gender in ('Male','Female'));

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
    (id, username, display_name, country, gender, date_of_birth)
  values (
    new.id,
    nullif(new.raw_user_meta_data ->> 'username', ''),
    nullif(new.raw_user_meta_data ->> 'display_name', ''),
    nullif(new.raw_user_meta_data ->> 'country', ''),
    case when new.raw_user_meta_data ->> 'gender' in ('Male','Female')
         then new.raw_user_meta_data ->> 'gender' else null end,
    v_dob
  )
  on conflict (id) do update
    set display_name = coalesce(public.profiles.display_name, excluded.display_name),
        country = coalesce(public.profiles.country, excluded.country),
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