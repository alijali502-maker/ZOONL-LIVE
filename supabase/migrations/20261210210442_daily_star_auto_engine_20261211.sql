
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists public.broadcaster_daily_stars (
  broadcaster_id uuid not null references auth.users(id) on delete cascade,
  day_utc date not null,
  total_coins bigint not null default 0 check (total_coins >= 0),
  current_star smallint not null default 0 check (current_star between 0 and 5),
  updated_at timestamptz not null default now(),
  primary key (broadcaster_id, day_utc)
);

create table if not exists public.daily_star_bonus_claims (
  id uuid primary key default gen_random_uuid(),
  broadcaster_id uuid not null references auth.users(id) on delete cascade,
  day_utc date not null,
  star smallint not null check (star between 1 and 5),
  bonus_diamonds bigint not null check (bonus_diamonds > 0),
  source_transaction_id bigint not null references public.zoonl_live_gift_transactions(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint daily_star_bonus_claims_once_per_day unique (broadcaster_id, day_utc, star)
);

create table if not exists public.daily_star_gift_records (
  id bigint generated always as identity primary key,
  source_transaction_id bigint not null unique references public.zoonl_live_gift_transactions(id) on delete restrict,
  broadcaster_id uuid not null references auth.users(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete restrict,
  sender_name text not null default 'ZOONL User',
  room_id uuid references public.live_rooms(id) on delete set null,
  day_utc date not null,
  gift_code text not null,
  gift_name text not null,
  coins_spent bigint not null check (coins_spent > 0),
  total_coins_after bigint not null check (total_coins_after >= 0),
  star_before smallint not null check (star_before between 0 and 5),
  star_after smallint not null check (star_after between 0 and 5),
  bonus_diamonds bigint not null default 0 check (bonus_diamonds >= 0),
  created_at timestamptz not null default now()
);

create index if not exists idx_daily_star_gifts_broadcaster_day_created
  on public.daily_star_gift_records (broadcaster_id, day_utc, created_at desc);
create index if not exists idx_daily_star_gifts_room_created
  on public.daily_star_gift_records (room_id, created_at desc);

alter table public.broadcaster_daily_stars enable row level security;
alter table public.daily_star_bonus_claims enable row level security;
alter table public.daily_star_gift_records enable row level security;

revoke all on public.broadcaster_daily_stars from anon, authenticated;
revoke all on public.daily_star_bonus_claims from anon, authenticated;
revoke all on public.daily_star_gift_records from anon, authenticated;
grant select on public.broadcaster_daily_stars to authenticated;
grant select on public.daily_star_bonus_claims to authenticated;
grant select on public.daily_star_gift_records to authenticated;

drop policy if exists "Authenticated users can read daily star progress" on public.broadcaster_daily_stars;
create policy "Authenticated users can read daily star progress"
  on public.broadcaster_daily_stars for select to authenticated using (true);

drop policy if exists "Users can read their own daily star bonus claims" on public.daily_star_bonus_claims;
create policy "Users can read their own daily star bonus claims"
  on public.daily_star_bonus_claims for select to authenticated
  using (broadcaster_id = (select auth.uid()));

drop policy if exists "Authenticated users can read daily star gift records" on public.daily_star_gift_records;
create policy "Authenticated users can read daily star gift records"
  on public.daily_star_gift_records for select to authenticated using (true);

create or replace function private.apply_daily_star_gift()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, auth, private
as $function$
declare
  v_day date;
  v_total bigint;
  v_previous_star smallint;
  v_new_star smallint;
  v_star integer;
  v_bonus bigint;
  v_bonus_total bigint := 0;
  v_claim_id uuid;
  v_sender_name text;
  v_wallet_balance bigint;
begin
  if new.project_name is distinct from 'ZOONL LIVE'
     or new.status is distinct from 'ZOONL_LIVE_COMPLETED'
     or new.receiver_id is null
     or new.sender_id is null
     or new.coins_spent is null
     or new.coins_spent <= 0 then
    return new;
  end if;

  if exists (
    select 1 from public.daily_star_gift_records
    where source_transaction_id = new.id
  ) then
    return new;
  end if;

  v_day := (coalesce(new.created_at, now()) at time zone 'UTC')::date;

  insert into public.broadcaster_daily_stars
    (broadcaster_id, day_utc, total_coins, current_star, updated_at)
  values
    (new.receiver_id, v_day, new.coins_spent, 0, now())
  on conflict (broadcaster_id, day_utc) do update
    set total_coins = public.broadcaster_daily_stars.total_coins + excluded.total_coins,
        updated_at = now()
  returning total_coins, current_star
    into v_total, v_previous_star;

  v_new_star := case
    when v_total >= 2000000 then 5
    when v_total >= 1000000 then 4
    when v_total >= 200000 then 3
    when v_total >= 50000 then 2
    when v_total >= 10000 then 1
    else 0
  end;

  update public.broadcaster_daily_stars
     set current_star = v_new_star,
         updated_at = now()
   where broadcaster_id = new.receiver_id
     and day_utc = v_day;

  select coalesce(
           nullif(btrim(p.display_name), ''),
           nullif(btrim(p.username), ''),
           'ZOONL User'
         )
    into v_sender_name
    from public.profiles p
   where p.id = new.sender_id;
  v_sender_name := coalesce(v_sender_name, 'ZOONL User');

  if v_new_star > v_previous_star then
    for v_star in (v_previous_star + 1)..v_new_star loop
      v_bonus := case v_star
        when 1 then 500
        when 2 then 2000
        when 3 then 5000
        when 4 then 20000
        when 5 then 50000
        else 0
      end;

      if v_bonus > 0 then
        v_claim_id := null;
        insert into public.daily_star_bonus_claims
          (broadcaster_id, day_utc, star, bonus_diamonds, source_transaction_id)
        values
          (new.receiver_id, v_day, v_star, v_bonus, new.id)
        on conflict (broadcaster_id, day_utc, star) do nothing
        returning id into v_claim_id;

        if v_claim_id is not null then
          update public.wallets
             set diamonds = coalesce(diamonds, 0) + v_bonus,
                 updated_at = now()
           where user_id = new.receiver_id
          returning diamonds into v_wallet_balance;

          if not found then
            raise exception 'DAILY_STAR_WALLET_MISSING';
          end if;

          insert into public.wallet_transactions
            (user_id, transaction_type, currency, amount, reference_id, description, created_at)
          values
            (new.receiver_id, 'daily_star_bonus', 'diamonds', v_bonus, v_claim_id,
             'ZOONL LIVE daily star ' || v_star::text || ' bonus', coalesce(new.created_at, now()));

          v_bonus_total := v_bonus_total + v_bonus;
        end if;
      end if;
    end loop;
  end if;

  insert into public.daily_star_gift_records
    (source_transaction_id, broadcaster_id, sender_id, sender_name, room_id,
     day_utc, gift_code, gift_name, coins_spent, total_coins_after,
     star_before, star_after, bonus_diamonds, created_at)
  values
    (new.id, new.receiver_id, new.sender_id, v_sender_name, new.room_id,
     v_day, coalesce(new.zoonl_gift_code, ''), coalesce(new.zoonl_gift_name, 'Live Gift'),
     new.coins_spent, v_total, v_previous_star, v_new_star, v_bonus_total,
     coalesce(new.created_at, now()))
  on conflict (source_transaction_id) do nothing;

  return new;
end;
$function$;

revoke all on function private.apply_daily_star_gift() from public, anon, authenticated;

drop trigger if exists trg_apply_daily_star_gift on public.zoonl_live_gift_transactions;
create trigger trg_apply_daily_star_gift
  after insert on public.zoonl_live_gift_transactions
  for each row execute function private.apply_daily_star_gift();

do $publication$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'broadcaster_daily_stars'
  ) then
    alter publication supabase_realtime add table public.broadcaster_daily_stars;
  end if;
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'daily_star_gift_records'
  ) then
    alter publication supabase_realtime add table public.daily_star_gift_records;
  end if;
end;
$publication$;
