alter table public.profiles
  add column if not exists last_notified_user_level integer;
