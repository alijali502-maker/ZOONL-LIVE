-- ZOONL Creator Monetization Center: owner-controlled policy and auditable revenue ledger.
-- Google/AdMob revenue is recorded as received and verified by a trusted server process.
-- ZOONL applies its own 50/50 allocation; Google does not set this split.

create table if not exists public.creator_monetization_settings (
  id smallint primary key default 1 check (id = 1),
  minimum_followers bigint not null default 5000 check (minimum_followers >= 0),
  minimum_valid_views bigint not null default 50000 check (minimum_valid_views >= 0),
  minimum_valid_likes bigint not null default 100000 check (minimum_valid_likes >= 0),
  creator_share_percent numeric(5,2) not null default 50.00 check (creator_share_percent between 0 and 100),
  zoonl_share_percent numeric(5,2) not null default 50.00 check (zoonl_share_percent between 0 and 100),
  minimum_payout numeric(14,2),
  payout_currency text not null default 'USD',
  applications_enabled boolean not null default true,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  constraint creator_monetization_split_total check (creator_share_percent + zoonl_share_percent = 100)
);

insert into public.creator_monetization_settings (id)
values (1)
on conflict (id) do nothing;

create table if not exists public.creator_monetization_metric_snapshots (
  creator_user_id uuid primary key references auth.users(id) on delete cascade,
  followers_count bigint not null default 0 check (followers_count >= 0),
  valid_views_count bigint not null default 0 check (valid_views_count >= 0),
  valid_likes_count bigint not null default 0 check (valid_likes_count >= 0),
  daily_new_followers bigint not null default 0 check (daily_new_followers >= 0),
  daily_valid_views bigint not null default 0 check (daily_valid_views >= 0),
  daily_valid_likes bigint not null default 0 check (daily_valid_likes >= 0),
  measured_at timestamptz not null default now(),
  source text not null default 'server_validated'
);

create table if not exists public.creator_monetization_applications (
  id uuid primary key default gen_random_uuid(),
  creator_user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending','approved','rejected','paused','disabled')),
  followers_at_application bigint not null,
  valid_views_at_application bigint not null,
  valid_likes_at_application bigint not null,
  creator_note text,
  review_note text,
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists creator_monetization_one_pending_application
  on public.creator_monetization_applications (creator_user_id)
  where status = 'pending';

create table if not exists public.creator_monetization_accounts (
  creator_user_id uuid primary key references auth.users(id) on delete cascade,
  status text not null default 'not_monetized'
    check (status in ('not_monetized','active','paused','disabled')),
  approved_application_id uuid references public.creator_monetization_applications(id) on delete set null,
  approved_by uuid references auth.users(id) on delete set null,
  approved_at timestamptz,
  updated_at timestamptz not null default now()
);

create table if not exists public.creator_google_revenue_batches (
  id uuid primary key default gen_random_uuid(),
  provider text not null default 'google_admob' check (provider = 'google_admob'),
  source_reference text not null unique,
  reporting_period_start date not null,
  reporting_period_end date not null,
  currency text not null default 'USD',
  gross_revenue numeric(16,4) not null check (gross_revenue >= 0),
  adjustments numeric(16,4) not null default 0,
  eligible_net_revenue numeric(16,4) not null check (eligible_net_revenue >= 0),
  creator_pool_amount numeric(16,4) not null check (creator_pool_amount >= 0),
  zoonl_share_amount numeric(16,4) not null check (zoonl_share_amount >= 0),
  status text not null default 'pending'
    check (status in ('pending','verified','allocated','reversed')),
  provider_payload_hash text,
  received_at timestamptz not null default now(),
  verified_at timestamptz,
  verified_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint creator_google_revenue_period check (reporting_period_end >= reporting_period_start),
  constraint creator_google_revenue_split check (
    round(creator_pool_amount + zoonl_share_amount, 4) = round(eligible_net_revenue, 4)
  )
);

create table if not exists public.creator_earnings_ledger (
  id uuid primary key default gen_random_uuid(),
  creator_user_id uuid not null references auth.users(id) on delete cascade,
  revenue_batch_id uuid not null references public.creator_google_revenue_batches(id) on delete restrict,
  amount numeric(16,4) not null check (amount > 0),
  currency text not null default 'USD',
  entry_type text not null default 'creator_revenue_share'
    check (entry_type in ('creator_revenue_share','payout_debit','adjustment_credit','adjustment_debit')),
  status text not null default 'pending'
    check (status in ('pending','available','paid','reversed')),
  idempotency_key text not null unique,
  description text,
  created_at timestamptz not null default now(),
  available_at timestamptz,
  paid_at timestamptz
);

create table if not exists public.creator_payout_requests (
  id uuid primary key default gen_random_uuid(),
  creator_user_id uuid not null references auth.users(id) on delete cascade,
  amount numeric(16,2) not null check (amount > 0),
  currency text not null default 'USD',
  status text not null default 'pending'
    check (status in ('pending','approved','rejected','processing','paid','cancelled')),
  creator_note text,
  owner_note text,
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  paid_at timestamptz,
  provider_reference text,
  created_at timestamptz not null default now()
);

create table if not exists public.creator_monetization_audit_log (
  id bigint generated always as identity primary key,
  actor_user_id uuid references auth.users(id) on delete set null,
  action text not null,
  target_user_id uuid references auth.users(id) on delete set null,
  record_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists creator_earnings_creator_status_idx
  on public.creator_earnings_ledger (creator_user_id, status, created_at desc);
create index if not exists creator_earnings_batch_idx
  on public.creator_earnings_ledger (revenue_batch_id);
create index if not exists creator_payout_creator_status_idx
  on public.creator_payout_requests (creator_user_id, status, created_at desc);
create index if not exists creator_applications_status_idx
  on public.creator_monetization_applications (status, created_at desc);

alter table public.creator_monetization_settings enable row level security;
alter table public.creator_monetization_metric_snapshots enable row level security;
alter table public.creator_monetization_applications enable row level security;
alter table public.creator_monetization_accounts enable row level security;
alter table public.creator_google_revenue_batches enable row level security;
alter table public.creator_earnings_ledger enable row level security;
alter table public.creator_payout_requests enable row level security;
alter table public.creator_monetization_audit_log enable row level security;

drop policy if exists creator_monetization_settings_read on public.creator_monetization_settings;
create policy creator_monetization_settings_read on public.creator_monetization_settings
  for select to authenticated using (true);
drop policy if exists creator_monetization_settings_owner_write on public.creator_monetization_settings;
create policy creator_monetization_settings_owner_write on public.creator_monetization_settings
  for all to authenticated using (public.is_zoonl_owner()) with check (public.is_zoonl_owner());

drop policy if exists creator_metric_owner_or_self_read on public.creator_monetization_metric_snapshots;
create policy creator_metric_owner_or_self_read on public.creator_monetization_metric_snapshots
  for select to authenticated using (creator_user_id = auth.uid() or public.is_zoonl_owner());

drop policy if exists creator_application_owner_or_self_read on public.creator_monetization_applications;
create policy creator_application_owner_or_self_read on public.creator_monetization_applications
  for select to authenticated using (creator_user_id = auth.uid() or public.is_zoonl_owner());
drop policy if exists creator_application_self_insert on public.creator_monetization_applications;
create policy creator_application_self_insert on public.creator_monetization_applications
  for insert to authenticated with check (creator_user_id = auth.uid() and status = 'pending');

drop policy if exists creator_account_owner_or_self_read on public.creator_monetization_accounts;
create policy creator_account_owner_or_self_read on public.creator_monetization_accounts
  for select to authenticated using (creator_user_id = auth.uid() or public.is_zoonl_owner());

drop policy if exists creator_revenue_owner_read on public.creator_google_revenue_batches;
create policy creator_revenue_owner_read on public.creator_google_revenue_batches
  for select to authenticated using (public.is_zoonl_owner());

drop policy if exists creator_earnings_owner_or_self_read on public.creator_earnings_ledger;
create policy creator_earnings_owner_or_self_read on public.creator_earnings_ledger
  for select to authenticated using (creator_user_id = auth.uid() or public.is_zoonl_owner());

drop policy if exists creator_payout_owner_or_self_read on public.creator_payout_requests;
create policy creator_payout_owner_or_self_read on public.creator_payout_requests
  for select to authenticated using (creator_user_id = auth.uid() or public.is_zoonl_owner());
drop policy if exists creator_payout_self_insert on public.creator_payout_requests;
create policy creator_payout_self_insert on public.creator_payout_requests
  for insert to authenticated with check (creator_user_id = auth.uid() and status = 'pending');

drop policy if exists creator_audit_owner_read on public.creator_monetization_audit_log;
create policy creator_audit_owner_read on public.creator_monetization_audit_log
  for select to authenticated using (public.is_zoonl_owner());

-- Only trusted server-side service-role jobs may write Google revenue, validated metrics,
-- creator allocations, wallet-ledger rows, or payout settlement state.
revoke insert, update, delete on public.creator_monetization_metric_snapshots from anon, authenticated;
revoke insert, update, delete on public.creator_google_revenue_batches from anon, authenticated;
revoke insert, update, delete on public.creator_earnings_ledger from anon, authenticated;
revoke update, delete on public.creator_monetization_accounts from anon, authenticated;
revoke update, delete on public.creator_monetization_applications from anon, authenticated;
revoke update, delete on public.creator_payout_requests from anon, authenticated;
revoke insert, update, delete on public.creator_monetization_audit_log from anon, authenticated;

grant select on public.creator_monetization_settings to authenticated;
grant select on public.creator_monetization_metric_snapshots to authenticated;
grant select, insert on public.creator_monetization_applications to authenticated;
grant select on public.creator_monetization_accounts to authenticated;
grant select on public.creator_earnings_ledger to authenticated;
grant select on public.creator_payout_requests to authenticated;
grant insert, select on public.creator_payout_requests to authenticated;
grant select on public.creator_monetization_audit_log to authenticated;
