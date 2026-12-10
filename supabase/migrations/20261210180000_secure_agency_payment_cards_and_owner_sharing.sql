-- Owner-controlled, per-application agency payment cards.
create table if not exists public.owner_agency_payment_accounts (
  id uuid primary key default gen_random_uuid(),
  label text not null,
  country text not null,
  currency text not null,
  method_type text not null check (method_type in ('bank','wallet','other')),
  account_holder text not null,
  bank_name text,
  account_number text,
  iban text,
  wallet_provider text,
  wallet_number text,
  branch_details text,
  instructions text,
  is_active boolean not null default true,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.agency_payment_account_shares (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.agency_applications(id) on delete cascade,
  account_id uuid not null references public.owner_agency_payment_accounts(id) on delete restrict,
  shared_by uuid not null references auth.users(id),
  shared_at timestamptz not null default now(),
  hidden_at timestamptz,
  unique(application_id, account_id)
);

alter table public.owner_agency_payment_accounts enable row level security;
alter table public.agency_payment_account_shares enable row level security;
grant select, insert, update, delete on public.owner_agency_payment_accounts to authenticated;
grant select, insert, update, delete on public.agency_payment_account_shares to authenticated;

drop policy if exists owner_manage_agency_payment_accounts on public.owner_agency_payment_accounts;
create policy owner_manage_agency_payment_accounts on public.owner_agency_payment_accounts
  for all to authenticated
  using (public.is_zoonl_owner())
  with check (public.is_zoonl_owner());

drop policy if exists owner_manage_agency_payment_account_shares on public.agency_payment_account_shares;
create policy owner_manage_agency_payment_account_shares on public.agency_payment_account_shares
  for all to authenticated
  using (public.is_zoonl_owner())
  with check (public.is_zoonl_owner());

create or replace function public.owner_share_agency_payment_account(
  p_application_id uuid,
  p_account_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare v_app public.agency_applications%rowtype;
begin
  if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  select * into v_app from public.agency_applications where id=p_application_id for update;
  if not found then raise exception 'APPLICATION_NOT_FOUND'; end if;
  if v_app.application_status in ('approved','rejected') or v_app.deposit_receipt_path is not null then
    raise exception 'PAYMENT_CARD_SHARING_CLOSED';
  end if;
  if not exists(select 1 from public.owner_agency_payment_accounts a where a.id=p_account_id and a.is_active) then
    raise exception 'PAYMENT_ACCOUNT_NOT_ACTIVE';
  end if;
  insert into public.agency_payment_account_shares(application_id,account_id,shared_by,hidden_at)
  values(p_application_id,p_account_id,auth.uid(),null)
  on conflict(application_id,account_id) do update set shared_by=excluded.shared_by,shared_at=now(),hidden_at=null;
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(v_app.applicant_id,'Agency deposit payment details','The Owner shared a secure payment account card for your agency application. Open your Agency Portal to view it.','agency_payment',p_application_id,false);
  return jsonb_build_object('success',true,'application_id',p_application_id);
end;
$$;

create or replace function public.get_my_shared_agency_payment_accounts(p_application_id uuid)
returns table (
  share_id uuid,
  account_id uuid,
  label text,
  country text,
  currency text,
  method_type text,
  account_holder text,
  bank_name text,
  account_number text,
  iban text,
  wallet_provider text,
  wallet_number text,
  branch_details text,
  instructions text,
  shared_at timestamptz
)
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
begin
  if auth.uid() is null or not exists(
    select 1 from public.agency_applications app
    where app.id=p_application_id and app.applicant_id=auth.uid()
      and app.deposit_receipt_path is null
      and app.application_status not in ('approved','rejected')
  ) then
    raise exception 'APPLICATION_ACCESS_DENIED';
  end if;
  return query
  select s.id,a.id,a.label,a.country,a.currency,a.method_type,a.account_holder,
         a.bank_name,a.account_number,a.iban,a.wallet_provider,a.wallet_number,
         a.branch_details,a.instructions,s.shared_at
  from public.agency_payment_account_shares s
  join public.owner_agency_payment_accounts a on a.id=s.account_id
  where s.application_id=p_application_id and s.hidden_at is null and a.is_active
  order by s.shared_at desc;
end;
$$;

create or replace function public.hide_agency_payment_cards_after_receipt()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if new.deposit_receipt_path is not null and
     (old.deposit_receipt_path is distinct from new.deposit_receipt_path) then
    update public.agency_payment_account_shares
      set hidden_at=coalesce(hidden_at,now())
      where application_id=new.id and hidden_at is null;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_hide_agency_payment_cards_after_receipt on public.agency_applications;
create trigger trg_hide_agency_payment_cards_after_receipt
after update of deposit_receipt_path on public.agency_applications
for each row execute function public.hide_agency_payment_cards_after_receipt();

create or replace function public.agency_update_own_payment_details(
  p_application_id uuid,
  p_phone text,
  p_whatsapp text,
  p_account_holder text,
  p_bank_name text,
  p_iban text,
  p_bank_country text,
  p_bank_currency text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare v_app public.agency_applications%rowtype;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into v_app from public.agency_applications
    where id=p_application_id and applicant_id=auth.uid() for update;
  if not found then raise exception 'APPLICATION_NOT_FOUND'; end if;
  if v_app.application_status not in ('documents_submitted','approved') then
    raise exception 'AGENCY_DETAILS_NOT_EDITABLE_YET';
  end if;
  if not exists(
    select 1 from public.host_verification_submissions h
    where h.user_id=auth.uid() and h.verification_status='approved'
      and h.date_of_birth <= (current_date - interval '18 years')::date
  ) then raise exception 'ADULT_VERIFICATION_REQUIRED'; end if;
  if nullif(trim(p_phone),'') is null or nullif(trim(p_whatsapp),'') is null
     or nullif(trim(p_account_holder),'') is null or nullif(trim(p_bank_name),'') is null
     or nullif(trim(p_iban),'') is null or nullif(trim(p_bank_country),'') is null
     or nullif(trim(p_bank_currency),'') is null then
    raise exception 'ALL_AGENCY_PAYMENT_DETAILS_REQUIRED';
  end if;
  if p_bank_country <> coalesce(v_app.contact_details->>'country','') then
    raise exception 'BANK_COUNTRY_MUST_MATCH_AGENCY_COUNTRY';
  end if;
  update public.agency_applications
  set contact_details=coalesce(contact_details,'{}'::jsonb) ||
        jsonb_build_object('phone',trim(p_phone),'whatsapp',trim(p_whatsapp)),
      bank_account_holder=trim(p_account_holder),
      bank_name=trim(p_bank_name),
      bank_iban=upper(regexp_replace(trim(p_iban),'\\s','','g')),
      bank_country=trim(p_bank_country),
      bank_currency=upper(trim(p_bank_currency))
  where id=p_application_id;
  if v_app.agency_id is not null then
    update public.agencies
    set contact_details=coalesce(contact_details,'{}'::jsonb) ||
          jsonb_build_object('phone',trim(p_phone),'whatsapp',trim(p_whatsapp)),
        official_topup_number=case when agency_type in ('topup','both') then trim(p_phone) else official_topup_number end,
        official_whatsapp_number=case when agency_type in ('topup','both') then trim(p_whatsapp) else official_whatsapp_number end
    where id=v_app.agency_id and owner_id=auth.uid();
  end if;
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  select owner_user_id,'Agency payment details updated',
         v_app.proposed_name || ' updated its bank and contact details. Review the Agency Portal.',
         'agency_application',p_application_id,false
  from public.owner_control_settings where id=1 and owner_user_id is not null;
  return jsonb_build_object('success',true,'updated',true);
end;
$$;

revoke all on function public.owner_share_agency_payment_account(uuid,uuid) from public, anon;
revoke all on function public.get_my_shared_agency_payment_accounts(uuid) from public, anon;
revoke all on function public.agency_update_own_payment_details(uuid,text,text,text,text,text,text,text) from public, anon;
revoke all on function public.hide_agency_payment_cards_after_receipt() from public, anon, authenticated;
grant execute on function public.owner_share_agency_payment_account(uuid,uuid) to authenticated;
grant execute on function public.get_my_shared_agency_payment_accounts(uuid) to authenticated;
grant execute on function public.agency_update_own_payment_details(uuid,text,text,text,text,text,text,text) to authenticated;
