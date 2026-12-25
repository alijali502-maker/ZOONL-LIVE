-- Unified owner-managed gifts and the classic 25-gift catalogue under
-- the secure zoonl_send_live_gift transaction path.
-- Stable CATALOG_<source UUID> codes let owner price/media edits sync safely.

insert into public.zoonl_live_gifts (
  project_name, zoonl_gift_code, zoonl_gift_name, category, original_sound_fx,
  animation_url, sound_url, broadcast_duration_sec, coin_price,
  creator_remuneration_coins, reward_points, is_active, sort_order,
  image_url, preview_url, animation_3d_url, asset_path
)
select
  'ZOONL LIVE',
  'CATALOG_' || replace(g.id::text, '-', ''),
  g.gift_name,
  coalesce(nullif(btrim(g.category), ''), 'General'),
  coalesce(nullif(g.gift_config->>'original_sound_fx', ''),
           nullif(g.gift_config->>'sound_fx', ''), ''),
  coalesce(g.animation_url, ''),
  coalesce(g.sound_url, ''),
  greatest(15, least(20, coalesce(nullif(g.gift_config->>'broadcast_duration_sec','')::integer, 15))),
  g.coin_price,
  coalesce(g.diamond_value, 0),
  0,
  g.is_active,
  1000 + row_number() over (order by g.created_at, g.id),
  g.image_url,
  g.preview_url,
  g.animation_3d_url,
  nullif(g.gift_config->>'asset_path','')
from public.gifts g
where g.is_active = true
  and not exists (
    select 1 from public.zoonl_live_gifts z
    where z.zoonl_gift_code = 'CATALOG_' || replace(g.id::text, '-', '')
  );

alter table public.zoonl_live_gifts
  drop constraint if exists zoonl_live_gifts_coin_price_check;
alter table public.zoonl_live_gifts
  add constraint zoonl_live_gifts_coin_price_check check (coin_price >= 0);

create or replace function public.owner_update_gift_price(p_gift_id uuid, p_coin_price bigint)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth'
as $function$
declare
  v_gift_name text;
begin
  if auth.uid() is null then
    raise exception 'LOGIN_REQUIRED';
  end if;
  if not public.is_zoonl_owner() then
    raise exception 'OWNER_ONLY';
  end if;
  if p_gift_id is null or p_coin_price is null or p_coin_price < 0 then
    raise exception 'INVALID_GIFT_PRICE';
  end if;

  update public.gifts
     set coin_price = p_coin_price
   where id = p_gift_id
   returning gift_name into v_gift_name;
  if not found then
    raise exception 'GIFT_NOT_FOUND';
  end if;

  update public.zoonl_live_gifts
     set coin_price = p_coin_price
   where zoonl_gift_code = 'CATALOG_' || replace(p_gift_id::text, '-', '');

  return jsonb_build_object('success', true, 'gift_name', v_gift_name, 'coin_price', p_coin_price);
end;
$function$;

create or replace function public.owner_update_gift_assets(
  p_gift_id uuid, p_gift_name text, p_diamond_value bigint,
  p_model_url text, p_animation_url text, p_sound_url text, p_image_url text
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth'
as $function$
declare
  v_name text;
begin
  if auth.uid() is null then
    raise exception 'LOGIN_REQUIRED';
  end if;
  if not public.is_zoonl_owner() then
    raise exception 'OWNER_ONLY';
  end if;
  if p_gift_id is null
     or nullif(trim(p_gift_name), '') is null
     or p_diamond_value is null
     or p_diamond_value < 0 then
    raise exception 'INVALID_GIFT_DATA';
  end if;

  update public.gifts
     set gift_name = trim(p_gift_name),
         diamond_value = p_diamond_value,
         animation_3d_url = nullif(trim(coalesce(p_model_url, '')), ''),
         animation_url = nullif(trim(coalesce(p_animation_url, '')), ''),
         sound_url = nullif(trim(coalesce(p_sound_url, '')), ''),
         image_url = nullif(trim(coalesce(p_image_url, '')), '')
   where id = p_gift_id
   returning gift_name into v_name;

  if not found then
    raise exception 'GIFT_NOT_FOUND';
  end if;

  update public.zoonl_live_gifts
     set zoonl_gift_name = v_name,
         creator_remuneration_coins = p_diamond_value,
         animation_3d_url = nullif(trim(coalesce(p_model_url, '')), ''),
         animation_url = nullif(trim(coalesce(p_animation_url, '')), ''),
         sound_url = nullif(trim(coalesce(p_sound_url, '')), ''),
         image_url = nullif(trim(coalesce(p_image_url, '')), '')
   where zoonl_gift_code = 'CATALOG_' || replace(p_gift_id::text, '-', '');

  return jsonb_build_object('success', true, 'gift_name', v_name);
end;
$function$;
