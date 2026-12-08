create or replace function public.sync_zoonl_public_profile_from_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.user_public_profiles
    (user_id, zoonl_id, username, avatar_url, bio, display_name, country,
     profile_background_url, user_level, wealth_level, talent_level, is_verified)
  values
    (new.id,
     nextval('public.zoonl_numeric_id_seq'::regclass)::text,
     coalesce(nullif(new.username, ''), 'user_' || left(replace(new.id::text, '-', ''), 12)),
     new.avatar_url,
     coalesce(new.bio, ''),
     new.display_name,
     new.country,
     new.profile_background_url,
     coalesce(new.user_level, 1),
     coalesce(new.wealth_level, 1),
     coalesce(new.talent_level, 1),
     coalesce(new.is_verified, false))
  on conflict (user_id) do update
    set username = coalesce(nullif(new.username, ''), public.user_public_profiles.username),
        avatar_url = excluded.avatar_url,
        bio = excluded.bio,
        display_name = excluded.display_name,
        country = excluded.country,
        profile_background_url = excluded.profile_background_url,
        user_level = excluded.user_level,
        wealth_level = excluded.wealth_level,
        talent_level = excluded.talent_level,
        is_verified = excluded.is_verified;
  return new;
end;
$$;
revoke all on function public.sync_zoonl_public_profile_from_profile() from public, anon, authenticated;

update public.user_public_profiles upp
set username = p.username
from public.profiles p
where p.id = upp.user_id
  and nullif(p.username, '') is not null;
