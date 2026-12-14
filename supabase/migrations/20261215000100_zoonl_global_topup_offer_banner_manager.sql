-- Owner-controlled global Top-up offer banner configuration.
-- This migration intentionally does not change wallet balances or transaction history.

create table if not exists public.zoonl_topup_offer_settings (
  id boolean primary key default true check (id = true),
  is_enabled boolean not null default false,
  banner_image_path text,
  title text not null default 'Special Top-up Offer',
  subtitle text not null default 'Recharge more • Get more Coins',
  starts_at timestamptz,
  ends_at timestamptz,
  show_on_home boolean not null default true,
  show_on_manual_topup boolean not null default true,
  show_on_agency_topup boolean not null default true,
  tier_1_min_coins bigint not null default 500000 check (tier_1_min_coins > 0),
  tier_1_bonus_percent numeric(5,2) not null default 3 check (tier_1_bonus_percent between 0 and 100),
  tier_2_min_coins bigint not null default 5000000 check (tier_2_min_coins > 0),
  tier_2_bonus_percent numeric(5,2) not null default 5 check (tier_2_bonus_percent between 0 and 100),
  tier_3_min_coins bigint not null default 10000000 check (tier_3_min_coins > 0),
  tier_3_bonus_percent numeric(5,2) not null default 6 check (tier_3_bonus_percent between 0 and 100),
  svip_duration_days integer not null default 5 check (svip_duration_days between 1 and 365),
  vvip_duration_days integer not null default 5 check (vvip_duration_days between 1 and 365),
  updated_by uuid references auth.users(id),
  updated_at timestamptz not null default now(),
  constraint zoonl_topup_offer_tiers_ordered check (
    tier_1_min_coins < tier_2_min_coins and tier_2_min_coins < tier_3_min_coins
  )
);

insert into public.zoonl_topup_offer_settings(id)
values(true)
on conflict(id) do nothing;

alter table public.zoonl_topup_offer_settings enable row level security;
revoke all on public.zoonl_topup_offer_settings from anon, authenticated;

insert into storage.buckets(id,name,public)
values('zoonl-topup-banners','zoonl-topup-banners',true)
on conflict(id) do update set public=true;

drop policy if exists "zoonl_topup_banner_owner_upload" on storage.objects;
create policy "zoonl_topup_banner_owner_upload"
on storage.objects for insert to authenticated
with check (bucket_id='zoonl-topup-banners' and public.is_zoonl_owner());

drop policy if exists "zoonl_topup_banner_owner_update" on storage.objects;
create policy "zoonl_topup_banner_owner_update"
on storage.objects for update to authenticated
using (bucket_id='zoonl-topup-banners' and public.is_zoonl_owner())
with check (bucket_id='zoonl-topup-banners' and public.is_zoonl_owner());

drop policy if exists "zoonl_topup_banner_owner_delete" on storage.objects;
create policy "zoonl_topup_banner_owner_delete"
on storage.objects for delete to authenticated
using (bucket_id='zoonl-topup-banners' and public.is_zoonl_owner());

create or replace function public.get_public_zoonl_topup_offer()
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog','public','auth'
as $function$
declare r public.zoonl_topup_offer_settings%rowtype;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into r from public.zoonl_topup_offer_settings where id=true;
  if not found then return jsonb_build_object('active',false); end if;
  return jsonb_build_object(
    'active', r.is_enabled
      and (r.starts_at is null or r.starts_at <= now())
      and (r.ends_at is null or r.ends_at >= now()),
    'is_enabled',r.is_enabled,
    'banner_image_path',r.banner_image_path,
    'title',r.title,'subtitle',r.subtitle,
    'starts_at',r.starts_at,'ends_at',r.ends_at,
    'show_on_home',r.show_on_home,
    'show_on_manual_topup',r.show_on_manual_topup,
    'show_on_agency_topup',r.show_on_agency_topup,
    'tiers',jsonb_build_array(
      jsonb_build_object('min_coins',r.tier_1_min_coins,'bonus_percent',r.tier_1_bonus_percent,'membership','SVIP','duration_days',r.svip_duration_days),
      jsonb_build_object('min_coins',r.tier_2_min_coins,'bonus_percent',r.tier_2_bonus_percent,'membership','VVIP','duration_days',r.vvip_duration_days),
      jsonb_build_object('min_coins',r.tier_3_min_coins,'bonus_percent',r.tier_3_bonus_percent,'membership','VVIP','duration_days',r.vvip_duration_days)
    ),
    'updated_at',r.updated_at
  );
end;
$function$;

create or replace function public.owner_save_zoonl_topup_offer(
  p_is_enabled boolean,
  p_banner_image_path text,
  p_title text,
  p_subtitle text,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_show_on_home boolean,
  p_show_on_manual_topup boolean,
  p_show_on_agency_topup boolean,
  p_tier_1_min_coins bigint,
  p_tier_1_bonus_percent numeric,
  p_tier_2_min_coins bigint,
  p_tier_2_bonus_percent numeric,
  p_tier_3_min_coins bigint,
  p_tier_3_bonus_percent numeric,
  p_svip_duration_days integer,
  p_vvip_duration_days integer
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog','public','auth','storage'
as $function$
begin
  if auth.uid() is null or not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  if p_title is null or length(trim(p_title))=0 or length(p_title)>100 then raise exception 'INVALID_OFFER_TITLE'; end if;
  if p_subtitle is null or length(p_subtitle)>180 then raise exception 'INVALID_OFFER_SUBTITLE'; end if;
  if p_tier_1_min_coins<=0 or p_tier_2_min_coins<=p_tier_1_min_coins or p_tier_3_min_coins<=p_tier_2_min_coins then raise exception 'INVALID_OFFER_THRESHOLDS'; end if;
  if p_tier_1_bonus_percent not between 0 and 100 or p_tier_2_bonus_percent not between 0 and 100 or p_tier_3_bonus_percent not between 0 and 100 then raise exception 'INVALID_OFFER_PERCENT'; end if;
  if p_svip_duration_days not between 1 and 365 or p_vvip_duration_days not between 1 and 365 then raise exception 'INVALID_MEMBERSHIP_DURATION'; end if;
  if p_starts_at is not null and p_ends_at is not null and p_ends_at<=p_starts_at then raise exception 'INVALID_OFFER_PERIOD'; end if;
  if p_banner_image_path is not null and not exists(
    select 1 from storage.objects where bucket_id='zoonl-topup-banners' and name=p_banner_image_path
  ) then raise exception 'BANNER_IMAGE_NOT_FOUND'; end if;

  insert into public.zoonl_topup_offer_settings(
    id,is_enabled,banner_image_path,title,subtitle,starts_at,ends_at,
    show_on_home,show_on_manual_topup,show_on_agency_topup,
    tier_1_min_coins,tier_1_bonus_percent,tier_2_min_coins,tier_2_bonus_percent,
    tier_3_min_coins,tier_3_bonus_percent,svip_duration_days,vvip_duration_days,
    updated_by,updated_at
  ) values(
    true,p_is_enabled,p_banner_image_path,trim(p_title),trim(p_subtitle),p_starts_at,p_ends_at,
    p_show_on_home,p_show_on_manual_topup,p_show_on_agency_topup,
    p_tier_1_min_coins,p_tier_1_bonus_percent,p_tier_2_min_coins,p_tier_2_bonus_percent,
    p_tier_3_min_coins,p_tier_3_bonus_percent,p_svip_duration_days,p_vvip_duration_days,
    auth.uid(),now()
  )
  on conflict(id) do update set
    is_enabled=excluded.is_enabled,banner_image_path=excluded.banner_image_path,
    title=excluded.title,subtitle=excluded.subtitle,starts_at=excluded.starts_at,ends_at=excluded.ends_at,
    show_on_home=excluded.show_on_home,show_on_manual_topup=excluded.show_on_manual_topup,
    show_on_agency_topup=excluded.show_on_agency_topup,
    tier_1_min_coins=excluded.tier_1_min_coins,tier_1_bonus_percent=excluded.tier_1_bonus_percent,
    tier_2_min_coins=excluded.tier_2_min_coins,tier_2_bonus_percent=excluded.tier_2_bonus_percent,
    tier_3_min_coins=excluded.tier_3_min_coins,tier_3_bonus_percent=excluded.tier_3_bonus_percent,
    svip_duration_days=excluded.svip_duration_days,vvip_duration_days=excluded.vvip_duration_days,
    updated_by=auth.uid(),updated_at=now();

  return jsonb_build_object('success',true,'updated_at',now());
end;
$function$;

grant execute on function public.get_public_zoonl_topup_offer() to authenticated;
grant execute on function public.owner_save_zoonl_topup_offer(boolean,text,text,text,timestamptz,timestamptz,boolean,boolean,boolean,bigint,numeric,bigint,numeric,bigint,numeric,integer,integer) to authenticated;
