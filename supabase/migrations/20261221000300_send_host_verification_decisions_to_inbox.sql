create or replace function public.owner_review_host_verification(
  p_submission_id uuid,
  p_decision text,
  p_review_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = 'pg_catalog', 'public', 'auth'
as $function$
declare
  v_decision text := lower(trim(coalesce(p_decision,'')));
  v_submission public.host_verification_submissions%rowtype;
  v_message text;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not (public.is_zoonl_owner() or public.is_zoonl_admin_allowed('review_hosts')) then
    raise exception 'PERMISSION_DENIED';
  end if;
  if v_decision not in ('approved','rejected') then raise exception 'INVALID_DECISION'; end if;
  select * into v_submission from public.host_verification_submissions where id=p_submission_id for update;
  if not found then raise exception 'SUBMISSION_NOT_FOUND'; end if;
  if v_submission.verification_status<>'pending' then raise exception 'SUBMISSION_ALREADY_REVIEWED'; end if;
  update public.host_verification_submissions
    set verification_status=v_decision,
        review_note=coalesce(nullif(trim(p_review_note),''),review_note),
        reviewed_by=auth.uid(),reviewed_at=now()
    where id=p_submission_id;
  update public.profiles set is_verified=(v_decision='approved') where id=v_submission.user_id;
  v_message := case when v_decision='approved'
    then 'ZOONL LIVE: Your host identity verification is approved. Your verified host status is now active.'
    else 'ZOONL LIVE: Your host identity verification needs an update. Review the note in Host Verification and resubmit if required. Note: ' || coalesce(nullif(trim(p_review_note),''),'No additional note was provided.')
  end;
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(v_submission.user_id,
    case when v_decision='approved' then 'Host Verification Approved' else 'Host Verification Update' end,
    v_message,'host_verification',p_submission_id,false);
  insert into public.private_messages(sender_id,receiver_id,message,message_type)
  values(auth.uid(),v_submission.user_id,v_message,'text');
  insert into public.admin_audit_logs(admin_id,action_type,target_table,target_id,action_details)
  values(auth.uid(),'host_verification_'||v_decision,'host_verification_submissions',p_submission_id,
    jsonb_build_object('user_id',v_submission.user_id,'review_note',p_review_note));
  return jsonb_build_object('success',true,'submission_id',p_submission_id,
    'user_id',v_submission.user_id,'verification_status',v_decision);
end
$function$;
