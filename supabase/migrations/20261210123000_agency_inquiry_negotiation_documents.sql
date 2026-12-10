-- ZOONL LIVE: staged agency inquiry, Owner negotiation, private documents and settlement identity.
alter table public.agency_applications
  add column if not exists request_message text,
  add column if not exists negotiated_deposit_amount numeric(12,2) not null default 300,
  add column if not exists owner_upload_request text,
  add column if not exists id_front_path text,
  add column if not exists id_back_path text,
  add column if not exists bank_account_holder text,
  add column if not exists bank_name text,
  add column if not exists bank_iban text,
  add column if not exists bank_country text,
  add column if not exists bank_currency text,
  add column if not exists bank_proof_path text,
  add column if not exists documents_submitted_at timestamptz;

create table if not exists public.agency_application_messages (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.agency_applications(id) on delete cascade,
  sender_id uuid not null,
  sender_role text not null check(sender_role in ('applicant','owner')),
  message text not null check(length(trim(message)) between 1 and 2000),
  message_type text not null default 'chat' check(message_type in ('chat','upload_request','system')),
  created_at timestamptz not null default now()
);
alter table public.agency_application_messages enable row level security;
drop policy if exists agency_application_messages_read on public.agency_application_messages;
create policy agency_application_messages_read on public.agency_application_messages for select to authenticated
using(exists(select 1 from public.agency_applications a where a.id=application_id and
 (a.applicant_id=auth.uid() or public.is_zoonl_owner() or public.is_zoonl_admin_allowed('manage_agencies'))));
grant select on public.agency_application_messages to authenticated;

create or replace function public.submit_agency_inquiry(p_proposed_name text,p_agency_type text,p_contact_details jsonb,p_message text)
returns uuid language plpgsql security definer set search_path=pg_catalog,public,auth as $$
declare v_uid uuid:=auth.uid(); v_id uuid; v_owner uuid;
begin
 if v_uid is null then raise exception 'LOGIN_REQUIRED'; end if;
 if not exists(select 1 from public.host_verification_submissions h where h.user_id=v_uid and h.verification_status='approved' and h.date_of_birth <= (current_date-interval '18 years')::date) then raise exception 'APPROVED_ADULT_KYC_REQUIRED'; end if;
 if nullif(trim(p_proposed_name),'') is null then raise exception 'AGENCY_NAME_REQUIRED'; end if;
 if lower(trim(coalesce(p_agency_type,''))) not in ('streamer','topup','both') then raise exception 'INVALID_AGENCY_TYPE'; end if;
 if coalesce(p_contact_details,'{}'::jsonb)='{}'::jsonb then raise exception 'CONTACT_DETAILS_REQUIRED'; end if;
 if nullif(trim(p_message),'') is null then raise exception 'INITIAL_MESSAGE_REQUIRED'; end if;
 if exists(select 1 from public.agency_applications where applicant_id=v_uid and application_status in ('inquiry','upload_requested','documents_submitted','pending')) then raise exception 'OPEN_AGENCY_REQUEST_EXISTS'; end if;
 insert into public.agency_applications(applicant_id,proposed_name,contact_details,application_status,agency_type,deposit_amount,deposit_status,negotiated_deposit_amount,request_message)
 values(v_uid,trim(p_proposed_name),p_contact_details,'inquiry',lower(trim(p_agency_type)),300,'pending',300,trim(p_message)) returning id into v_id;
 insert into public.agency_application_messages(application_id,sender_id,sender_role,message,message_type) values(v_id,v_uid,'applicant',trim(p_message),'chat');
 select owner_user_id into v_owner from public.owner_control_settings where id=1;
 if v_owner is not null then insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
 values(v_owner,'New Agency Request',trim(p_proposed_name)||' sent an agency request. Open Owner Master Control → Agency Registry to reply.', 'agency_application',v_id,false); end if;
 return v_id;
end $$;

create or replace function public.owner_reply_agency_inquiry(p_application_id uuid,p_message text,p_request_uploads boolean,p_discounted_amount numeric default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth as $$
declare v_app public.agency_applications%rowtype; v_amount numeric(12,2); v_status text;
begin
 if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 if nullif(trim(p_message),'') is null then raise exception 'REPLY_REQUIRED'; end if;
 select * into v_app from public.agency_applications where id=p_application_id for update;
 if not found then raise exception 'APPLICATION_NOT_FOUND'; end if;
 if v_app.application_status not in ('inquiry','upload_requested') then raise exception 'REQUEST_NOT_OPEN'; end if;
 v_amount:=coalesce(p_discounted_amount,v_app.negotiated_deposit_amount,300);
 if v_amount<0 or v_amount>300 then raise exception 'INVALID_NEGOTIATED_AMOUNT'; end if;
 v_status:=case when p_request_uploads then 'upload_requested' else 'inquiry' end;
 update public.agency_applications set application_status=v_status,negotiated_deposit_amount=v_amount,
 owner_upload_request=case when p_request_uploads then trim(p_message) else owner_upload_request end,
 review_note=trim(p_message),reviewed_by=auth.uid(),reviewed_at=now() where id=p_application_id;
 insert into public.agency_application_messages(application_id,sender_id,sender_role,message,message_type)
 values(p_application_id,auth.uid(),'owner',trim(p_message),case when p_request_uploads then 'upload_request' else 'chat' end);
 insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
 values(v_app.applicant_id,case when p_request_uploads then 'Agency documents requested' else 'Agency request reply' end,
 trim(p_message)||case when p_request_uploads then ' You can now upload your ID, bank details and the agreed deposit receipt in your Agency Portal.' else '' end,
 'agency_application',p_application_id,false);
 return jsonb_build_object('success',true,'application_status',v_status,'agreed_deposit_amount',v_amount);
end $$;

create or replace function public.submit_agency_documents(
 p_application_id uuid,p_id_front_path text,p_id_back_path text,p_bank_account_holder text,p_bank_name text,p_bank_iban text,
 p_bank_country text,p_bank_currency text,p_bank_proof_path text,p_deposit_reference text,p_deposit_receipt_path text
) returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth,storage as $$
declare v_uid uuid:=auth.uid(); v_app public.agency_applications%rowtype;
begin
 if v_uid is null then raise exception 'LOGIN_REQUIRED'; end if;
 select * into v_app from public.agency_applications where id=p_application_id and applicant_id=v_uid for update;
 if not found then raise exception 'APPLICATION_NOT_FOUND'; end if;
 if v_app.application_status<>'upload_requested' then raise exception 'OWNER_HAS_NOT_REQUESTED_DOCUMENTS'; end if;
 if nullif(trim(p_id_front_path),'') is null or nullif(trim(p_id_back_path),'') is null or nullif(trim(p_bank_account_holder),'') is null
 or nullif(trim(p_bank_name),'') is null or nullif(trim(p_bank_iban),'') is null or nullif(trim(p_bank_country),'') is null
 or nullif(trim(p_bank_currency),'') is null or nullif(trim(p_bank_proof_path),'') is null or nullif(trim(p_deposit_reference),'') is null
 or nullif(trim(p_deposit_receipt_path),'') is null then raise exception 'ALL_AGENCY_DOCUMENTS_REQUIRED'; end if;
 if p_bank_country<>coalesce(v_app.contact_details->>'country','') then raise exception 'BANK_COUNTRY_MUST_MATCH_AGENCY_COUNTRY'; end if;
 if exists(select 1 from (values(p_id_front_path),(p_id_back_path),(p_bank_proof_path),(p_deposit_receipt_path)) x(path)
 where path not like v_uid::text||'/%' or not exists(select 1 from storage.objects o where o.bucket_id='agency-documents-private' and o.name=x.path)) then
 raise exception 'PRIVATE_DOCUMENT_UPLOAD_MISSING'; end if;
 update public.agency_applications set id_front_path=p_id_front_path,id_back_path=p_id_back_path,
 bank_account_holder=trim(p_bank_account_holder),bank_name=trim(p_bank_name),bank_iban=upper(regexp_replace(trim(p_bank_iban),'\s','','g')),
 bank_country=trim(p_bank_country),bank_currency=upper(trim(p_bank_currency)),bank_proof_path=p_bank_proof_path,
 deposit_reference=trim(p_deposit_reference),deposit_receipt_path=p_deposit_receipt_path,deposit_amount=negotiated_deposit_amount,
 deposit_status='pending',application_status='documents_submitted',documents_submitted_at=now() where id=p_application_id;
 insert into public.agency_application_messages(application_id,sender_id,sender_role,message,message_type)
 values(p_application_id,v_uid,'applicant','I have uploaded the requested identity, bank and agreed deposit documents.','system');
 select owner_user_id into v_uid from public.owner_control_settings where id=1;
 if v_uid is not null then insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
 values(v_uid,'Agency documents submitted',v_app.proposed_name||' submitted agency documents for verification.','agency_application',p_application_id,false); end if;
 return jsonb_build_object('success',true,'application_status','documents_submitted');
end $$;

create or replace function public.send_agency_application_message(p_application_id uuid,p_message text)
returns uuid language plpgsql security definer set search_path=pg_catalog,public,auth as $$
declare v_uid uuid:=auth.uid(); v_app public.agency_applications%rowtype; v_id uuid; v_owner boolean;
begin
 if v_uid is null then raise exception 'LOGIN_REQUIRED'; end if;
 if nullif(trim(p_message),'') is null or length(trim(p_message))>2000 then raise exception 'INVALID_MESSAGE'; end if;
 select * into v_app from public.agency_applications where id=p_application_id for update;
 if not found then raise exception 'APPLICATION_NOT_FOUND'; end if;
 v_owner:=public.is_zoonl_owner();
 if v_app.applicant_id<>v_uid and not v_owner then raise exception 'PERMISSION_DENIED'; end if;
 if v_app.application_status in ('approved','rejected') then raise exception 'APPLICATION_CLOSED'; end if;
 insert into public.agency_application_messages(application_id,sender_id,sender_role,message,message_type)
 values(p_application_id,v_uid,case when v_owner then 'owner' else 'applicant' end,trim(p_message),'chat') returning id into v_id;
 if v_owner then
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read) values(v_app.applicant_id,'Agency request reply',trim(p_message),'agency_application',p_application_id,false);
 else
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  select owner_user_id,'Agency applicant message',trim(p_message),'agency_application',p_application_id,false from public.owner_control_settings where id=1 and owner_user_id is not null;
 end if;
 return v_id;
end $$;

create or replace function public.owner_set_agency_deposit_status(p_application_id uuid,p_deposit_status text,p_review_note text default null)
returns boolean language plpgsql security definer set search_path=pg_catalog,public,auth as $$
declare v_status text:=lower(trim(coalesce(p_deposit_status,''))); v_app public.agency_applications%rowtype;
begin
 if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 if v_status not in ('verified','rejected','pending') then raise exception 'INVALID_DEPOSIT_STATUS'; end if;
 select * into v_app from public.agency_applications where id=p_application_id for update;
 if not found then raise exception 'APPLICATION_NOT_FOUND'; end if;
 if v_app.application_status<>'documents_submitted' then raise exception 'AGENCY_DOCUMENTS_NOT_SUBMITTED'; end if;
 if v_status='verified' and (v_app.deposit_receipt_path is null or v_app.deposit_amount<>v_app.negotiated_deposit_amount) then raise exception 'AGREED_DEPOSIT_RECEIPT_REQUIRED'; end if;
 update public.agency_applications set deposit_status=v_status,review_note=coalesce(nullif(trim(p_review_note),''),review_note) where id=p_application_id;
 insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
 values(v_app.applicant_id,'Agency deposit review',coalesce(nullif(trim(p_review_note),''),'Your agreed agency deposit status is now '||v_status||'.'),'agency_application',p_application_id,false);
 return true;
end $$;

create or replace function public.owner_review_agency_application(p_application_id uuid,p_decision text,p_review_note text default null)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public,auth as $$
declare v_app public.agency_applications%rowtype; v_decision text:=lower(trim(coalesce(p_decision,'')));
 v_code text; v_agency_id uuid; v_access_id bigint; v_access_type text; v_topup_number text; v_whatsapp_number text;
begin
 if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
 if v_decision not in ('approved','rejected') then raise exception 'INVALID_DECISION'; end if;
 select * into v_app from public.agency_applications where id=p_application_id for update;
 if not found then raise exception 'APPLICATION_NOT_FOUND'; end if;
 if v_app.application_status<>'documents_submitted' and v_decision='approved' then raise exception 'AGENCY_DOCUMENTS_MUST_BE_SUBMITTED_FIRST'; end if;
 if v_decision='approved' then
  if v_app.deposit_status<>'verified' or v_app.deposit_amount<>v_app.negotiated_deposit_amount then raise exception 'AGREED_DEPOSIT_MUST_BE_VERIFIED'; end if;
  if v_app.id_front_path is null or v_app.id_back_path is null or v_app.bank_account_holder is null or v_app.bank_name is null or v_app.bank_iban is null or v_app.bank_proof_path is null then raise exception 'AGENCY_ID_AND_BANK_DOCUMENTS_REQUIRED'; end if;
  v_code:='ZAG-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,8));
  v_topup_number:=nullif(trim(coalesce(v_app.contact_details->>'phone','')),''); v_whatsapp_number:=nullif(trim(coalesce(v_app.contact_details->>'whatsapp','')),'');
  insert into public.agencies(agency_name,agency_code,agency_status,commission_percent,owner_id,agency_type,contact_details,country,official_topup_number,official_whatsapp_number)
  values(v_app.proposed_name,v_code,'approved',10,v_app.applicant_id,v_app.agency_type,coalesce(v_app.contact_details,'{}'::jsonb),
   nullif(trim(coalesce(v_app.contact_details->>'country','')),''),case when v_app.agency_type in ('topup','both') then v_topup_number else null end,
   case when v_app.agency_type in ('topup','both') then v_whatsapp_number else null end) returning id into v_agency_id;
  insert into public.agency_registration_codes(agency_id,code,is_active) values(v_agency_id,v_code,true);
  v_access_type:=case v_app.agency_type when 'streamer' then 'hosting' when 'topup' then 'topup' else 'both' end;
  insert into public.owner_agency_access(agency_application_id,agency_owner_id,agency_type,is_active,assigned_by)
  values(v_app.id,v_app.applicant_id,v_access_type,true,auth.uid()) returning id into v_access_id;
 end if;
 update public.agency_applications set application_status=v_decision,reviewed_at=now(),reviewed_by=auth.uid(),
 review_note=coalesce(nullif(trim(p_review_note),''),review_note),agency_id=v_agency_id where id=p_application_id;
 insert into public.admin_audit_logs(admin_id,action_type,target_table,target_id,action_details)
 values(auth.uid(),'agency_application_'||v_decision,'agency_applications',p_application_id,
 jsonb_build_object('agency_id',v_agency_id,'agency_code',v_code,'agency_owner_id',v_app.applicant_id,'agency_access_id',v_access_id,'agreed_deposit_amount',v_app.negotiated_deposit_amount));
 insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
 values(v_app.applicant_id,case when v_decision='approved' then 'Official Agency Approved' else 'Agency Application Update' end,
 case when v_decision='approved' then 'Your official ZOONL LIVE agency is approved. Your Agency ID is '||v_code||'. Open the Official Agency Portal to manage your agency.'
 else coalesce(nullif(trim(p_review_note),''),'Your agency application was not approved. Open the Agency Portal to review the update.') end,
 'agency_application',p_application_id,false);
 return jsonb_build_object('success',true,'application_id',p_application_id,'application_status',v_decision,'agency_id',v_agency_id,
 'agency_code',v_code,'agency_owner_id',case when v_decision='approved' then v_app.applicant_id else null end,'agency_access_id',v_access_id);
end $$;

revoke all on function public.submit_agency_inquiry(text,text,jsonb,text) from public,anon;
revoke all on function public.owner_reply_agency_inquiry(uuid,text,boolean,numeric) from public,anon;
revoke all on function public.submit_agency_documents(uuid,text,text,text,text,text,text,text,text,text,text) from public,anon;
revoke all on function public.send_agency_application_message(uuid,text) from public,anon;
revoke all on function public.owner_set_agency_deposit_status(uuid,text,text) from public,anon;
revoke all on function public.owner_review_agency_application(uuid,text,text) from public,anon;
grant execute on function public.submit_agency_inquiry(text,text,jsonb,text) to authenticated;
grant execute on function public.owner_reply_agency_inquiry(uuid,text,boolean,numeric) to authenticated;
grant execute on function public.submit_agency_documents(uuid,text,text,text,text,text,text,text,text,text,text) to authenticated;
grant execute on function public.send_agency_application_message(uuid,text) to authenticated;
grant execute on function public.owner_set_agency_deposit_status(uuid,text,text) to authenticated;
grant execute on function public.owner_review_agency_application(uuid,text,text) to authenticated;
