alter table public.profiles
  add column if not exists registration_completed boolean not null default false;

-- Existing accounts are already onboarded; only newly created profile rows
-- should start with registration_completed = false.
update public.profiles
set registration_completed = true
where registration_completed is distinct from true;
