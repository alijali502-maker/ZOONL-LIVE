create or replace function public.apply_streamer_gifting_history()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $function$
declare
  v_sender_name text;
begin
  if new.project_name <> 'ZOONL LIVE'
     or new.status <> 'ZOONL_LIVE_COMPLETED'
     or new.receiver_id is null
     or new.sender_id is null then
    return new;
  end if;

  select coalesce(display_name, 'ZOONL User')
    into v_sender_name
    from public.profiles
   where id = new.sender_id;

  insert into public.streamer_gifting_history
    (streamer_id, sender_id, sender_name, coins_sent, sent_at)
  values
    (new.receiver_id, new.sender_id, coalesce(v_sender_name, 'ZOONL User'),
     greatest(coalesce(new.coins_spent, 0), 0), new.created_at);

  return new;
end;
$function$;

drop trigger if exists trg_apply_streamer_gifting_history
  on public.zoonl_live_gift_transactions;

create trigger trg_apply_streamer_gifting_history
after insert on public.zoonl_live_gift_transactions
for each row execute function public.apply_streamer_gifting_history();
