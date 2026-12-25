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
    if coalesce(new.body, '') not ilike '%status: completed%' then
      new.body := trim(coalesce(new.body, '')) || ' • Status: COMPLETED';
    end if;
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

revoke all on function public.normalize_direct_topup_notification_sender() from public, anon;
