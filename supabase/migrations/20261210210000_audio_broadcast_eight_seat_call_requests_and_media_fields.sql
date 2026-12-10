alter table public.live_rooms
  add column if not exists guest_call_open boolean not null default false,
  add column if not exists guest_plus_open boolean not null default false;

alter table public.audio_room_themes
  add column if not exists background_url text,
  add column if not exists preview_url text,
  add column if not exists media_type text not null default 'image',
  add column if not exists storage_path text;

alter table public.zoonl_live_gifts
  add column if not exists image_url text,
  add column if not exists preview_url text,
  add column if not exists animation_3d_url text,
  add column if not exists asset_path text;

alter table public.room_guest_invitations
  drop constraint if exists room_guest_invitations_seat_number_check;
alter table public.room_guest_invitations
  add constraint room_guest_invitations_seat_number_check
  check (seat_number between 2 and 8);

alter table public.room_guest_seats
  add constraint room_guest_seats_seat_number_check
  check (seat_number between 2 and 8);

create unique index if not exists room_guest_seats_one_user_per_room
  on public.room_guest_seats(room_id, user_id)
  where user_id is not null;

create table if not exists public.room_guest_call_requests (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.live_rooms(id) on delete cascade,
  requester_id uuid not null references auth.users(id) on delete cascade,
  host_id uuid not null references auth.users(id) on delete cascade,
  seat_number integer not null check (seat_number between 2 and 8),
  request_status text not null default 'pending'
    check (request_status in ('pending','accepted','rejected','cancelled','expired')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now() + interval '30 seconds'),
  responded_at timestamptz
);

create index if not exists room_guest_call_requests_host_pending
  on public.room_guest_call_requests(room_id, host_id, created_at desc)
  where request_status='pending';

create unique index if not exists room_guest_call_requests_one_pending_per_user
  on public.room_guest_call_requests(room_id, requester_id)
  where request_status='pending';

alter table public.room_guest_call_requests enable row level security;

drop policy if exists room_guest_call_requests_read_participants
  on public.room_guest_call_requests;
create policy room_guest_call_requests_read_participants
  on public.room_guest_call_requests
  for select to authenticated
  using (requester_id = auth.uid() or host_id = auth.uid());

grant select on public.room_guest_call_requests to authenticated;

create or replace function public.room_set_guest_join_modes(
  p_room_id uuid, p_call_open boolean, p_plus_open boolean
)
returns boolean language plpgsql security definer
set search_path = pg_catalog, public, auth
as $function$
declare v_user uuid := auth.uid();
begin
  if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
  if coalesce(p_call_open,false) and coalesce(p_plus_open,false) then
    raise exception 'GUEST_JOIN_MODES_ARE_EXCLUSIVE';
  end if;
  update public.live_rooms
     set guest_call_open = coalesce(p_call_open,false),
         guest_plus_open = coalesce(p_plus_open,false)
   where id = p_room_id and owner_id = v_user
     and is_live = true and room_type = 'audio';
  if not found then raise exception 'HOST_ONLY_OR_AUDIO_ROOM_NOT_LIVE'; end if;
  return true;
end;
$function$;

create or replace function public.room_request_guest_call(
  p_room_id uuid, p_seat_number integer
)
returns uuid language plpgsql security definer
set search_path = pg_catalog, public, auth
as $function$
declare
  v_user uuid := auth.uid();
  v_room public.live_rooms%rowtype;
  v_request uuid;
begin
  if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_seat_number not between 2 and 8 then raise exception 'INVALID_GUEST_SEAT'; end if;
  select * into v_room from public.live_rooms where id=p_room_id for update;
  if not found or not v_room.is_live or v_room.room_type <> 'audio' then
    raise exception 'AUDIO_ROOM_NOT_LIVE';
  end if;
  if not v_room.guest_call_open or v_room.guest_plus_open then
    raise exception 'CALL_REQUESTS_NOT_OPEN';
  end if;
  if v_room.owner_id = v_user then raise exception 'HOST_CANNOT_REQUEST_OWN_SEAT'; end if;
  update public.room_guest_call_requests
     set request_status='expired', responded_at=now()
   where room_id=p_room_id and request_status='pending' and expires_at<=now();
  if exists(select 1 from public.room_guest_seats
     where room_id=p_room_id and user_id=v_user and seat_status in ('occupied','muted')) then
    raise exception 'GUEST_ALREADY_IN_ROOM';
  end if;
  if exists(select 1 from public.room_guest_seats
     where room_id=p_room_id and seat_number=p_seat_number and seat_status <> 'available') then
    raise exception 'GUEST_SEAT_NOT_AVAILABLE';
  end if;
  if exists(select 1 from public.room_guest_call_requests
     where room_id=p_room_id and requester_id=v_user and request_status='pending') then
    raise exception 'GUEST_CALL_REQUEST_ALREADY_PENDING';
  end if;
  insert into public.room_guest_call_requests(room_id,requester_id,host_id,seat_number)
  values(p_room_id,v_user,v_room.owner_id,p_seat_number)
  returning id into v_request;
  return v_request;
end;
$function$;

create or replace function public.room_respond_guest_call(
  p_request_id uuid, p_accept boolean
)
returns uuid language plpgsql security definer
set search_path = pg_catalog, public, auth
as $function$
declare
  v_user uuid := auth.uid();
  v_request public.room_guest_call_requests%rowtype;
  v_room public.live_rooms%rowtype;
  v_seat_id uuid;
begin
  if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into v_request from public.room_guest_call_requests
   where id=p_request_id and host_id=v_user and request_status='pending'
   for update;
  if not found then raise exception 'GUEST_CALL_REQUEST_NOT_AVAILABLE'; end if;
  if v_request.expires_at <= now() then
    update public.room_guest_call_requests
       set request_status='expired', responded_at=now() where id=p_request_id;
    return null;
  end if;
  select * into v_room from public.live_rooms where id=v_request.room_id for update;
  if not found or not v_room.is_live or v_room.owner_id <> v_user
     or v_room.room_type <> 'audio' or not v_room.guest_call_open then
    update public.room_guest_call_requests
       set request_status='cancelled', responded_at=now() where id=p_request_id;
    return null;
  end if;
  if not p_accept then
    update public.room_guest_call_requests
       set request_status='rejected', responded_at=now() where id=p_request_id;
    return null;
  end if;
  if exists(select 1 from public.room_guest_seats
      where room_id=v_request.room_id and user_id=v_request.requester_id
        and seat_status in ('occupied','muted')) then
    raise exception 'GUEST_ALREADY_IN_ROOM';
  end if;
  insert into public.room_guest_seats
    (room_id,seat_number,user_id,seat_status,is_video_enabled,is_audio_enabled)
  values
    (v_request.room_id,v_request.seat_number,v_request.requester_id,'occupied',false,true)
  on conflict (room_id,seat_number) do update
    set user_id=excluded.user_id, seat_status='occupied',
        is_video_enabled=false, is_audio_enabled=true
    where public.room_guest_seats.seat_status='available'
  returning id into v_seat_id;
  if v_seat_id is null then raise exception 'GUEST_SEAT_NOT_AVAILABLE'; end if;
  update public.room_guest_call_requests
     set request_status='accepted', responded_at=now() where id=p_request_id;
  return v_seat_id;
end;
$function$;

create or replace function public.room_join_open_guest_seat(
  p_room_id uuid, p_seat_number integer
)
returns uuid language plpgsql security definer
set search_path = pg_catalog, public, auth
as $function$
declare
  v_user uuid := auth.uid();
  v_room public.live_rooms%rowtype;
  v_seat_id uuid;
begin
  if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_seat_number not between 2 and 8 then raise exception 'INVALID_GUEST_SEAT'; end if;
  select * into v_room from public.live_rooms where id=p_room_id for update;
  if not found or not v_room.is_live or v_room.room_type <> 'audio' then
    raise exception 'AUDIO_ROOM_NOT_LIVE';
  end if;
  if not v_room.guest_plus_open or v_room.guest_call_open then
    raise exception 'OPEN_SEATS_NOT_AVAILABLE';
  end if;
  if v_room.owner_id = v_user then raise exception 'HOST_CANNOT_JOIN_OWN_GUEST_SEAT'; end if;
  if exists(select 1 from public.room_guest_seats
      where room_id=p_room_id and user_id=v_user and seat_status in ('occupied','muted')) then
    raise exception 'GUEST_ALREADY_IN_ROOM';
  end if;
  insert into public.room_guest_seats
    (room_id,seat_number,user_id,seat_status,is_video_enabled,is_audio_enabled)
  values
    (p_room_id,p_seat_number,v_user,'occupied',false,true)
  on conflict (room_id,seat_number) do update
    set user_id=excluded.user_id, seat_status='occupied',
        is_video_enabled=false, is_audio_enabled=true
    where public.room_guest_seats.seat_status='available'
  returning id into v_seat_id;
  if v_seat_id is null then raise exception 'GUEST_SEAT_NOT_AVAILABLE'; end if;
  return v_seat_id;
end;
$function$;

create or replace function public.room_invite_guest(
  p_room_id uuid, p_target_zoonl_id text, p_seat_number integer,
  p_video_enabled boolean default true, p_audio_enabled boolean default true
)
returns uuid language plpgsql security definer
set search_path = pg_catalog, public, auth
as $function$
declare
  v_user uuid := auth.uid();
  v_target uuid;
  v_room public.live_rooms%rowtype;
  v_invitation uuid;
begin
  if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
  if p_seat_number not between 2 and 8 then raise exception 'INVALID_GUEST_SEAT'; end if;
  select * into v_room from public.live_rooms where id=p_room_id for update;
  if not found or not v_room.is_live then raise exception 'ROOM_NOT_LIVE'; end if;
  if v_room.owner_id<>v_user then raise exception 'HOST_ONLY_ACTION'; end if;
  update public.room_guest_invitations
     set invite_status='expired',responded_at=now()
   where room_id=p_room_id and invite_status='pending' and expires_at<=now();
  select user_id into v_target from public.user_public_profiles
   where zoonl_id=trim(coalesce(p_target_zoonl_id,''));
  if v_target is null then raise exception 'ZOONL_ID_NOT_FOUND'; end if;
  if v_target=v_user then raise exception 'HOST_CANNOT_INVITE_SELF'; end if;
  if exists(select 1 from public.room_guest_seats
    where room_id=p_room_id and seat_number=p_seat_number and seat_status<>'available') then
    raise exception 'GUEST_SEAT_NOT_AVAILABLE';
  end if;
  if exists(select 1 from public.room_guest_seats
    where room_id=p_room_id and user_id=v_target and seat_status<>'available') then
    raise exception 'GUEST_ALREADY_IN_ROOM';
  end if;
  insert into public.room_guest_invitations
    (room_id,inviter_id,invitee_id,seat_number,is_video_enabled,is_audio_enabled)
  values
    (p_room_id,v_user,v_target,p_seat_number,coalesce(p_video_enabled,true),coalesce(p_audio_enabled,true))
  returning id into v_invitation;
  return v_invitation;
end;
$function$;

grant execute on function public.room_set_guest_join_modes(uuid,boolean,boolean) to authenticated;
grant execute on function public.room_request_guest_call(uuid,integer) to authenticated;
grant execute on function public.room_respond_guest_call(uuid,boolean) to authenticated;
grant execute on function public.room_join_open_guest_seat(uuid,integer) to authenticated;
grant execute on function public.room_invite_guest(uuid,text,integer,boolean,boolean) to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public'
      and tablename='room_guest_call_requests'
  ) then
    alter publication supabase_realtime add table public.room_guest_call_requests;
  end if;
end;
$$;
