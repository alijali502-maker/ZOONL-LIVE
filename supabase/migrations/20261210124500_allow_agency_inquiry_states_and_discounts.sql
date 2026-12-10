-- Allow the two-stage agency request lifecycle and Owner-approved deposit discounts.
alter table public.agency_applications
  drop constraint if exists agency_applications_application_status_check,
  drop constraint if exists agency_applications_deposit_check;
alter table public.agency_applications
  add constraint agency_applications_application_status_check
    check (application_status = any(array['inquiry','upload_requested','documents_submitted','pending','approved','rejected']::text[])),
  add constraint agency_applications_deposit_check
    check (deposit_amount >= 0 and deposit_amount <= 300 and deposit_status = any(array['pending','verified','rejected']::text[]));
