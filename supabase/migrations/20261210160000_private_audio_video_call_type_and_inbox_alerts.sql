alter table public.private_call_requests
  add column if not exists call_type text not null default 'audio'
  check (call_type in ('audio','video'));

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
  return new;
end;
$$;

drop trigger if exists trg_private_call_inbox_notification on public.private_call_requests;
create trigger trg_private_call_inbox_notification
after insert on public.private_call_requests
for each row execute function public.notify_private_call_inbox();
