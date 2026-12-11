drop policy if exists private_call_requests_insert_caller on public.private_call_requests;
drop policy if exists private_call_requests_update_participants on public.private_call_requests;

create policy private_call_requests_insert_caller
on public.private_call_requests
for insert
to authenticated
with check (
  caller_id = (select auth.uid())
  and callee_id <> (select auth.uid())
  and call_status = 'ringing'
);

create policy private_call_requests_update_participants
on public.private_call_requests
for update
to authenticated
using (
  (select auth.uid()) = caller_id
  or (select auth.uid()) = callee_id
)
with check (
  (select auth.uid()) = caller_id
  or (select auth.uid()) = callee_id
);

create or replace function public.guard_private_call_request()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  actor uuid := auth.uid();
begin
  if tg_op = 'INSERT' then
    if actor is null or new.caller_id <> actor or new.callee_id = actor or new.call_status <> 'ringing' then
      raise exception 'invalid private call request';
    end if;

    if not exists (
      select 1 from public.friendships f
      where (f.user_one = new.caller_id and f.user_two = new.callee_id)
         or (f.user_one = new.callee_id and f.user_two = new.caller_id)
    ) then
      raise exception 'private calls are available to friends only';
    end if;

    if exists (
      select 1 from public.user_blocks b
      where (b.blocker_id = new.caller_id and b.blocked_id = new.callee_id)
         or (b.blocker_id = new.callee_id and b.blocked_id = new.caller_id)
    ) then
      raise exception 'private calls are unavailable for blocked users';
    end if;

    return new;
  end if;

  if actor is null or (actor <> old.caller_id and actor <> old.callee_id) then
    raise exception 'not a private call participant';
  end if;

  if new.id is distinct from old.id
     or new.caller_id is distinct from old.caller_id
     or new.callee_id is distinct from old.callee_id
     or new.livekit_room is distinct from old.livekit_room
     or new.call_type is distinct from old.call_type
     or new.created_at is distinct from old.created_at then
    raise exception 'private call identity fields are immutable';
  end if;

  if old.call_status = 'ringing' then
    if actor = old.callee_id and new.call_status in ('accepted','rejected','unreachable','busy_hosting','busy') then
      if new.call_status = 'accepted' then
        new.answered_at := coalesce(new.answered_at, now());
      else
        new.answered_at := old.answered_at;
        new.ended_at := coalesce(new.ended_at, now());
      end if;
    elsif actor = old.caller_id and new.call_status in ('missed','cancelled') then
      new.answered_at := old.answered_at;
      new.ended_at := coalesce(new.ended_at, now());
    else
      raise exception 'invalid private call status transition';
    end if;
  elsif old.call_status = 'accepted' and new.call_status = 'ended' then
    new.answered_at := old.answered_at;
    new.ended_at := coalesce(new.ended_at, now());
  else
    raise exception 'private call is no longer active';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_guard_private_call_request on public.private_call_requests;
create trigger trg_guard_private_call_request
before insert or update on public.private_call_requests
for each row execute function public.guard_private_call_request();
