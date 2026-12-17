create or replace function public.route_topup_private_message_to_official_notification()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
begin
  if lower(coalesce(new.message_type, '')) = 'topup' then
    insert into public.user_notifications(
      user_id, title, body, notification_type, related_id, is_read
    ) values (
      new.receiver_id,
      'ZOONL LIVE • OFFICIAL TOP-UP',
      new.message,
      'official_topup_completed',
      null,
      false
    );
    return null;
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_route_topup_private_message_to_official_notification
  on public.private_messages;
create trigger trg_route_topup_private_message_to_official_notification
before insert on public.private_messages
for each row
execute function public.route_topup_private_message_to_official_notification();

create or replace function public.normalize_direct_topup_notification_sender()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
begin
  if new.notification_type in ('owner_topup_received', 'admin_topup_received') then
    new.title := 'ZOONL LIVE • OFFICIAL TOP-UP';
    new.notification_type := 'official_topup_completed';
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_normalize_direct_topup_notification_sender
  on public.user_notifications;
create trigger trg_normalize_direct_topup_notification_sender
before insert on public.user_notifications
for each row
execute function public.normalize_direct_topup_notification_sender();

revoke all on function public.route_topup_private_message_to_official_notification() from public, anon;
revoke all on function public.normalize_direct_topup_notification_sender() from public, anon;
