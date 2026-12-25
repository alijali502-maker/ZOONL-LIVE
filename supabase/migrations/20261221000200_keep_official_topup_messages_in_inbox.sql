create or replace function public.route_topup_private_message_to_official_notification()
returns trigger
language plpgsql
security definer
set search_path = 'pg_catalog', 'public'
as $function$
begin
  if lower(coalesce(new.message_type, '')) = 'topup' then
    new.message := 'ZOONL LIVE • OFFICIAL TOP-UP' || E'\n' || coalesce(new.message, 'Wallet top-up completed.');
    new.message_type := 'text';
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
    return new;
  end if;
  return new;
end;
$function$;
