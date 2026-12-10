create or replace function public.submit_agency_inquiry(
  p_proposed_name text,p_agency_type text,p_contact_details jsonb,p_message text
) returns uuid
language plpgsql security definer set search_path = pg_catalog, public, auth
as $$
declare v_uid uuid:=auth.uid(); v_id uuid; v_owner uuid;
begin
  if v_uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists(select 1 from public.host_verification_submissions h where h.user_id=v_uid and h.verification_status='approved' and h.date_of_birth <= (current_date - interval '18 years')::date) then
    raise exception 'ADULT_IDENTITY_VERIFICATION_REQUIRED';
  end if;
  if nullif(trim(p_proposed_name),'') is null then raise exception 'AGENCY_NAME_REQUIRED'; end if;
  if lower(trim(coalesce(p_agency_type,''))) not in ('streamer','topup','both') then raise exception 'INVALID_AGENCY_TYPE'; end if;
  if coalesce(p_contact_details,'{}'::jsonb)='{}'::jsonb then raise exception 'CONTACT_DETAILS_REQUIRED'; end if;
  if nullif(trim(p_message),'') is null then raise exception 'INITIAL_MESSAGE_REQUIRED'; end if;
  if exists(select 1 from public.agency_applications where applicant_id=v_uid and application_status in ('inquiry','upload_requested','documents_submitted','pending')) then raise exception 'OPEN_AGENCY_REQUEST_EXISTS'; end if;
  insert into public.agency_applications(applicant_id,proposed_name,contact_details,application_status,agency_type,deposit_amount,deposit_status,negotiated_deposit_amount,request_message)
  values(v_uid,trim(p_proposed_name),p_contact_details,'inquiry',lower(trim(p_agency_type)),300,'pending',300,trim(p_message))
  returning id into v_id;
  insert into public.agency_application_messages(application_id,sender_id,sender_role,message,message_type) values(v_id,v_uid,'applicant',trim(p_message),'chat');
  select owner_user_id into v_owner from public.owner_control_settings where id=1;
  if v_owner is not null then
    insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
    values(v_owner,'New Agency Request',trim(p_proposed_name)||' sent an agency request. Open Owner Master Control → Agency Registry to reply.','agency_application',v_id,false);
  end if;
  return v_id;
end;
$$;

create or replace function public.submit_agency_documents(
  p_application_id uuid,p_id_front_path text,p_id_back_path text,p_bank_account_holder text,p_bank_name text,
  p_bank_iban text,p_bank_country text,p_bank_currency text,p_bank_proof_path text,p_deposit_reference text,p_deposit_receipt_path text
) returns jsonb
language plpgsql security definer set search_path = pg_catalog, public, auth, storage
as $$
declare v_uid uuid:=auth.uid(); v_app public.agency_applications%rowtype;
begin
  if v_uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not exists(select 1 from public.host_verification_submissions h where h.user_id=v_uid and h.verification_status='approved' and h.date_of_birth <= (current_date - interval '18 years')::date) then
    raise exception 'ADULT_IDENTITY_VERIFICATION_REQUIRED';
  end if;
  select * into v_app from public.agency_applications where id=p_application_id and applicant_id=v_uid for update;
  if not found then raise exception 'APPLICATION_NOT_FOUND'; end if;
  if v_app.application_status <> 'upload_requested' then raise exception 'OWNER_HAS_NOT_REQUESTED_DOCUMENTS'; end if;
  if nullif(trim(p_id_front_path),'') is null or nullif(trim(p_id_back_path),'') is null or nullif(trim(p_bank_account_holder),'') is null or nullif(trim(p_bank_name),'') is null or nullif(trim(p_bank_iban),'') is null or nullif(trim(p_bank_country),'') is null or nullif(trim(p_bank_currency),'') is null or nullif(trim(p_bank_proof_path),'') is null or nullif(trim(p_deposit_reference),'') is null or nullif(trim(p_deposit_receipt_path),'') is null then raise exception 'ALL_AGENCY_DOCUMENTS_REQUIRED'; end if;
  if p_bank_country <> coalesce(v_app.contact_details->>'country','') then raise exception 'BANK_COUNTRY_MUST_MATCH_AGENCY_COUNTRY'; end if;
  if exists(select 1 from (values(p_id_front_path),(p_id_back_path),(p_bank_proof_path),(p_deposit_receipt_path)) x(path) where path not like v_uid::text||'/%' or not exists(select 1 from storage.objects o where o.bucket_id='agency-documents-private' and o.name=x.path)) then raise exception 'PRIVATE_DOCUMENT_UPLOAD_MISSING'; end if;
  update public.agency_applications set id_front_path=p_id_front_path,id_back_path=p_id_back_path,bank_account_holder=trim(p_bank_account_holder),bank_name=trim(p_bank_name),bank_iban=upper(regexp_replace(trim(p_bank_iban),'[[:space:]]','','g')),bank_country=trim(p_bank_country),bank_currency=upper(trim(p_bank_currency)),bank_proof_path=p_bank_proof_path,deposit_reference=trim(p_deposit_reference),deposit_receipt_path=p_deposit_receipt_path,deposit_amount=negotiated_deposit_amount,deposit_status='pending',application_status='documents_submitted',documents_submitted_at=now() where id=p_application_id;
  insert into public.agency_application_messages(application_id,sender_id,sender_role,message,message_type) values(p_application_id,v_uid,'applicant','I have uploaded the requested identity, bank and agreed deposit documents.','system');
  select owner_user_id into v_uid from public.owner_control_settings where id=1;
  if v_uid is not null then insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read) values(v_uid,'Agency documents submitted',v_app.proposed_name||' submitted agency documents for verification.','agency_application',p_application_id,false); end if;
  return jsonb_build_object('success',true,'application_status','documents_submitted');
end;
$$;
