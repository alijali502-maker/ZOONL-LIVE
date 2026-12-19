-- Keep date of birth private and immutable after the user saves it once.
create or replace function public.enforce_profile_dob_once()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
begin
  if new.date_of_birth > current_date then
    raise exception 'DATE_OF_BIRTH_INVALID';
  end if;

  if old.date_of_birth is not null
     and new.date_of_birth is distinct from old.date_of_birth then
    raise exception 'DATE_OF_BIRTH_IMMUTABLE';
  end if;

  return new;
end;
$$;

revoke all on function public.enforce_profile_dob_once() from public, anon, authenticated;

drop trigger if exists profiles_date_of_birth_once on public.profiles;
create trigger profiles_date_of_birth_once
before update of date_of_birth on public.profiles
for each row
execute function public.enforce_profile_dob_once();

comment on column public.profiles.date_of_birth is
  'Private account date of birth. Users may fill it once; it cannot be changed after it is saved.';

-- Read-only identity check for displaying the single trusted platform Owner badge.
-- This does not grant Owner permissions; privileged actions must still use is_zoonl_owner().
create or replace function public.is_zoonl_owner_user(p_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, auth
as $$
  select auth.uid() is not null
     and p_user_id is not null
     and exists (
       select 1
       from public.owner_control_settings
       where id = 1
         and owner_user_id = p_user_id
     );
$$;

revoke all on function public.is_zoonl_owner_user(uuid) from public, anon;
grant execute on function public.is_zoonl_owner_user(uuid) to authenticated;
