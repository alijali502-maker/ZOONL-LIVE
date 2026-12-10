create or replace function public.submit_agency_inquiry(
  p_proposed_name text,
  p_agency_type text,
  p_contact_details jsonb,
  p_message text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $function$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_owner uuid;
begin
  if v_uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if nullif(trim(p_proposed_name), '') is null then raise exception 'AGENCY_NAME_REQUIRED'; end if;
  if lower(trim(coalesce(p_agency_type, ''))) not in ('streamer', 'topup', 'both') then
    raise exception 'INVALID_AGENCY_TYPE';
  end if;
  if coalesce(p_contact_details, '{}'::jsonb) = '{}'::jsonb then
    raise exception 'CONTACT_DETAILS_REQUIRED';
  end if;
  if nullif(trim(p_message), '') is null then raise exception 'INITIAL_MESSAGE_REQUIRED'; end if;
  if exists (
    select 1 from public.agency_applications
    where applicant_id = v_uid
      and application_status in ('inquiry', 'upload_requested', 'documents_submitted', 'pending')
  ) then
    raise exception 'OPEN_AGENCY_REQUEST_EXISTS';
  end if;

  insert into public.agency_applications (
    applicant_id, proposed_name, contact_details, application_status,
    agency_type, deposit_amount, deposit_status, negotiated_deposit_amount,
    request_message
  ) values (
    v_uid, trim(p_proposed_name), p_contact_details, 'inquiry',
    lower(trim(p_agency_type)), 300, 'pending', 300, trim(p_message)
  )
  returning id into v_id;

  insert into public.agency_application_messages (
    application_id, sender_id, sender_role, message, message_type
  ) values (v_id, v_uid, 'applicant', trim(p_message), 'chat');

  select owner_user_id into v_owner
  from public.owner_control_settings
  where id = 1;

  if v_owner is not null then
    insert into public.user_notifications (
      user_id, title, body, notification_type, related_id, is_read
    ) values (
      v_owner, 'New Agency Request',
      trim(p_proposed_name) || ' sent an agency request. Open Owner Master Control → Agency Registry to reply.',
      'agency_application', v_id, false
    );
  end if;

  return v_id;
end;
$function$;

revoke all on function public.submit_agency_inquiry(text, text, jsonb, text) from public;
grant execute on function public.submit_agency_inquiry(text, text, jsonb, text) to authenticated;
