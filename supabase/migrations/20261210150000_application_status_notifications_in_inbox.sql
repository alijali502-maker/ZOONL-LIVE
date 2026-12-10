create or replace function public.notify_application_status_to_inbox()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_title text;
  v_body text;
  v_type text;
  v_user uuid;
  v_status text;
begin
  if tg_table_name = 'host_verification_submissions' then
    v_user := new.user_id;
    v_type := 'host_verification';
    v_status := new.verification_status;
    if tg_op = 'INSERT' then
      v_title := 'Host ID Submitted';
      v_body := 'Your documents were received. Status: UNDER PROCESS. Please wait for the Owner review.';
    elsif old.verification_status is distinct from new.verification_status then
      v_title := case when new.verification_status = 'approved' then 'Host ID Approved' else 'Host ID Review Update' end;
      v_body := case when new.verification_status = 'approved' then 'Your Host ID verification is approved.' else 'Your Host ID verification status is now ' || upper(new.verification_status) || '. ' || coalesce(new.review_note,'') end;
    else
      return new;
    end if;
  elsif tg_table_name = 'host_applications' then
    v_user := new.user_id;
    v_type := 'host_application';
    v_status := new.application_status;
    if tg_op = 'INSERT' then
      v_title := 'Host Application Received';
      v_body := 'Your Host application is UNDER PROCESS. You will receive an Inbox update after review.';
    elsif old.application_status is distinct from new.application_status then
      v_title := case when new.application_status = 'approved' then 'Host Application Approved' else 'Host Application Update' end;
      v_body := 'Your Host application status is now ' || upper(new.application_status) || '. ' || coalesce(new.review_note,'');
    else
      return new;
    end if;
  else
    v_user := new.applicant_id;
    v_type := 'agency_application';
    v_status := new.application_status;
    if tg_op = 'INSERT' then
      v_title := 'Agency Request Received';
      v_body := 'Your agency request is UNDER PROCESS. The Owner will reply in your agency request conversation.';
    elsif old.application_status is distinct from new.application_status then
      v_title := case when new.application_status = 'approved' then 'Agency Approved' else 'Agency Request Update' end;
      v_body := 'Your agency request status is now ' || upper(new.application_status) || '. ' || coalesce(new.review_note,'');
    else
      return new;
    end if;
  end if;

  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(v_user,v_title,v_body,v_type,new.id,false);
  return new;
end;
$$;

drop trigger if exists trg_host_verification_inbox_notifications on public.host_verification_submissions;
create trigger trg_host_verification_inbox_notifications
after insert or update of verification_status on public.host_verification_submissions
for each row execute function public.notify_application_status_to_inbox();

drop trigger if exists trg_host_application_inbox_notifications on public.host_applications;
create trigger trg_host_application_inbox_notifications
after insert or update of application_status on public.host_applications
for each row execute function public.notify_application_status_to_inbox();

drop trigger if exists trg_agency_application_inbox_notifications on public.agency_applications;
create trigger trg_agency_application_inbox_notifications
after insert or update of application_status on public.agency_applications
for each row execute function public.notify_application_status_to_inbox();
