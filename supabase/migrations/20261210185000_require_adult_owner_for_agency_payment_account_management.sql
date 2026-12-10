create or replace function public.owner_list_agency_payment_accounts()
returns table (id uuid,label text,country text,currency text,method_type text,account_holder text,bank_name text,account_number text,iban text,wallet_provider text,wallet_number text,branch_details text,instructions text,is_active boolean,created_at timestamptz)
language plpgsql security definer set search_path=pg_catalog,public,auth
as $$
begin
  if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  if not exists(select 1 from public.host_verification_submissions h where h.user_id=auth.uid() and h.verification_status='approved' and h.date_of_birth <= (current_date - interval '18 years')::date) then raise exception 'ADULT_IDENTITY_VERIFICATION_REQUIRED'; end if;
  return query select a.id,a.label,a.country,a.currency,a.method_type,a.account_holder,a.bank_name,a.account_number,a.iban,a.wallet_provider,a.wallet_number,a.branch_details,a.instructions,a.is_active,a.created_at from public.owner_agency_payment_accounts a order by a.created_at desc;
end;
$$;

create or replace function public.owner_save_agency_payment_account(
  p_account_id uuid,p_label text,p_country text,p_currency text,p_method_type text,
  p_account_holder text,p_bank_name text,p_account_number text,p_iban text,
  p_wallet_provider text,p_wallet_number text,p_branch_details text,p_instructions text,p_is_active boolean
) returns uuid
language plpgsql security definer set search_path=pg_catalog,public,auth
as $$
declare v_id uuid;
begin
  if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  if not exists(select 1 from public.host_verification_submissions h where h.user_id=auth.uid() and h.verification_status='approved' and h.date_of_birth <= (current_date - interval '18 years')::date) then raise exception 'ADULT_IDENTITY_VERIFICATION_REQUIRED'; end if;
  if nullif(trim(p_label),'') is null or nullif(trim(p_country),'') is null or nullif(trim(p_currency),'') is null or nullif(trim(p_account_holder),'') is null or p_method_type not in ('bank','wallet','other') or (nullif(trim(p_account_number),'') is null and nullif(trim(p_iban),'') is null and nullif(trim(p_wallet_number),'') is null) then raise exception 'INVALID_PAYMENT_ACCOUNT_DETAILS'; end if;
  if p_account_id is null then
    insert into public.owner_agency_payment_accounts(label,country,currency,method_type,account_holder,bank_name,account_number,iban,wallet_provider,wallet_number,branch_details,instructions,is_active,created_by)
    values(trim(p_label),trim(p_country),upper(trim(p_currency)),p_method_type,trim(p_account_holder),nullif(trim(p_bank_name),''),nullif(trim(p_account_number),''),nullif(upper(regexp_replace(trim(coalesce(p_iban,'')),'[[:space:]]','','g')),''),nullif(trim(p_wallet_provider),''),nullif(trim(p_wallet_number),''),nullif(trim(p_branch_details),''),nullif(trim(p_instructions),''),coalesce(p_is_active,true),auth.uid())
    returning id into v_id;
  else
    update public.owner_agency_payment_accounts set label=trim(p_label),country=trim(p_country),currency=upper(trim(p_currency)),method_type=p_method_type,account_holder=trim(p_account_holder),bank_name=nullif(trim(p_bank_name),''),account_number=nullif(trim(p_account_number),''),iban=nullif(upper(regexp_replace(trim(coalesce(p_iban,'')),'[[:space:]]','','g')),''),wallet_provider=nullif(trim(p_wallet_provider),''),wallet_number=nullif(trim(p_wallet_number),''),branch_details=nullif(trim(p_branch_details),''),instructions=nullif(trim(p_instructions),''),is_active=coalesce(p_is_active,true),updated_at=now()
    where id=p_account_id returning id into v_id;
    if v_id is null then raise exception 'PAYMENT_ACCOUNT_NOT_FOUND'; end if;
  end if;
  return v_id;
end;
$$;

create or replace function public.owner_share_agency_payment_account(p_application_id uuid,p_account_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth
as $$
declare v_app public.agency_applications%rowtype;
begin
  if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  if not exists(select 1 from public.host_verification_submissions h where h.user_id=auth.uid() and h.verification_status='approved' and h.date_of_birth <= (current_date - interval '18 years')::date) then raise exception 'ADULT_IDENTITY_VERIFICATION_REQUIRED'; end if;
  select * into v_app from public.agency_applications where id=p_application_id for update;
  if not found then raise exception 'APPLICATION_NOT_FOUND'; end if;
  if not exists(select 1 from public.host_verification_submissions h where h.user_id=v_app.applicant_id and h.verification_status='approved' and h.date_of_birth <= (current_date - interval '18 years')::date) then raise exception 'ADULT_IDENTITY_VERIFICATION_REQUIRED'; end if;
  if v_app.application_status in ('approved','rejected') or v_app.deposit_receipt_path is not null then raise exception 'PAYMENT_CARD_SHARING_CLOSED'; end if;
  if not exists(select 1 from public.owner_agency_payment_accounts a where a.id=p_account_id and a.is_active) then raise exception 'PAYMENT_ACCOUNT_NOT_ACTIVE'; end if;
  insert into public.agency_payment_account_shares(application_id,account_id,shared_by,hidden_at) values(p_application_id,p_account_id,auth.uid(),null)
  on conflict(application_id,account_id) do update set shared_by=excluded.shared_by,shared_at=now(),hidden_at=null;
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(v_app.applicant_id,'Agency deposit payment details','The Owner shared a secure payment account card for your agency application. Open your Agency Portal to view it.','agency_payment',p_application_id,false);
  return jsonb_build_object('success',true,'application_id',p_application_id);
end;
$$;

revoke all on function public.owner_list_agency_payment_accounts() from public,anon;
revoke all on function public.owner_save_agency_payment_account(uuid,text,text,text,text,text,text,text,text,text,text,text,text,boolean) from public,anon;
revoke all on function public.owner_share_agency_payment_account(uuid,uuid) from public,anon;
grant execute on function public.owner_list_agency_payment_accounts() to authenticated;
grant execute on function public.owner_save_agency_payment_account(uuid,text,text,text,text,text,text,text,text,text,text,text,text,boolean) to authenticated;
grant execute on function public.owner_share_agency_payment_account(uuid,uuid) to authenticated;
