create or replace function public.owner_share_agency_payment_account(p_application_id uuid,p_account_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth
as $$
declare v_app public.agency_applications%rowtype;
begin
  if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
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

create or replace function public.get_my_shared_agency_payment_accounts(p_application_id uuid)
returns table (share_id uuid,account_id uuid,label text,country text,currency text,method_type text,account_holder text,bank_name text,account_number text,iban text,wallet_provider text,wallet_number text,branch_details text,instructions text,shared_at timestamptz)
language plpgsql security definer set search_path=pg_catalog,public,auth
as $$
begin
  if auth.uid() is null or not exists(
    select 1 from public.agency_applications app join public.host_verification_submissions h on h.user_id=app.applicant_id
    where app.id=p_application_id and app.applicant_id=auth.uid() and app.deposit_receipt_path is null
      and app.application_status not in ('approved','rejected') and h.verification_status='approved'
      and h.date_of_birth <= (current_date - interval '18 years')::date
  ) then raise exception 'APPLICATION_ACCESS_DENIED'; end if;
  return query select s.id,a.id,a.label,a.country,a.currency,a.method_type,a.account_holder,a.bank_name,a.account_number,a.iban,a.wallet_provider,a.wallet_number,a.branch_details,a.instructions,s.shared_at
  from public.agency_payment_account_shares s join public.owner_agency_payment_accounts a on a.id=s.account_id
  where s.application_id=p_application_id and s.hidden_at is null and a.is_active order by s.shared_at desc;
end;
$$;
revoke all on function public.owner_share_agency_payment_account(uuid,uuid) from public,anon;
revoke all on function public.get_my_shared_agency_payment_accounts(uuid) from public,anon;
grant execute on function public.owner_share_agency_payment_account(uuid,uuid) to authenticated;
grant execute on function public.get_my_shared_agency_payment_accounts(uuid) to authenticated;
