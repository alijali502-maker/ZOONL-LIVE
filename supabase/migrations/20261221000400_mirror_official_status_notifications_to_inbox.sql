create or replace function public.mirror_official_status_notification_to_inbox()
returns trigger
language plpgsql
security definer
set search_path = 'pg_catalog', 'public', 'auth'
as $function$
begin
  if new.notification_type in ('agency_application','admin_role')
     and new.user_id is not null
     and auth.uid() is not null
     and auth.uid() <> new.user_id then
    insert into public.private_messages(sender_id,receiver_id,message,message_type)
    values(
      auth.uid(),
      new.user_id,
      'ZOONL LIVE • ' || coalesce(nullif(trim(new.title),''),'Official account update') ||
        E'\n' || coalesce(new.body,''),
      'text'
    );
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_mirror_official_status_notification_to_inbox on public.user_notifications;
create trigger trg_mirror_official_status_notification_to_inbox
after insert on public.user_notifications
for each row execute function public.mirror_official_status_notification_to_inbox();

revoke all on function public.mirror_official_status_notification_to_inbox() from public, anon, authenticated;
