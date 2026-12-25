alter table public.profiles
  add column if not exists first_name text,
  add column if not exists last_name text;

comment on column public.profiles.first_name is
  'User-provided first name captured during ZOONL registration.';
comment on column public.profiles.last_name is
  'User-provided last name captured during ZOONL registration.';
