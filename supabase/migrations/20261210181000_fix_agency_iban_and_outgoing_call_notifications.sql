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
      bank_iban=upper(regexp_replace(trim(p_iban),'[[:space:]]','','g')),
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

create or replace function public.notify_private_call_inbox()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(new.callee_id,
    case when new.call_type='video' then 'Incoming Video Call' else 'Incoming Audio Call' end,
    'A friend is calling you. Open the chat to answer.',
    'private_call',new.id,false);
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(new.caller_id,
    case when new.call_type='video' then 'Outgoing Video Call' else 'Outgoing Audio Call' end,
    'Your call request was sent. The call status will update when the recipient responds.',
    'private_call_outgoing',new.id,false);
  return new;
end;
$$;

revoke all on function public.agency_update_own_payment_details(uuid,text,text,text,text,text,text,text) from public, anon;
grant execute on function public.agency_update_own_payment_details(uuid,text,text,text,text,text,text,text) to authenticated;
revoke all on function public.notify_private_call_inbox() from public, anon, authenticated;
