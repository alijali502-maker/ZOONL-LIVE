-- Harden owner-only frame controls and remove direct client access to trigger-only
-- progression helpers and the legacy client-controlled game payout RPC.
-- SECURITY DEFINER functions still callable by authenticated users must perform
-- their own authorization checks; the Supabase linter reports these by design.

create or replace function public.owner_toggle_all_frames_store(p_is_in_store boolean)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $function$
begin
  if auth.uid() is null or not public.is_zoonl_owner() then
    raise exception 'OWNER_ONLY';
  end if;

  update public.wealth_levels
     set is_in_store = p_is_in_store
   where level between 1 and 50;
end;
$function$;

create or replace function public.owner_update_frame_store(
  p_level integer,
  p_is_in_store boolean,
  p_coin_price bigint,
  p_is_event boolean default false,
  p_event_tag text default null
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $function$
begin
  if auth.uid() is null or not public.is_zoonl_owner() then
    raise exception 'OWNER_ONLY';
  end if;
  if p_level is null or p_level < 1 or p_level > 50 then
    raise exception 'INVALID_FRAME_LEVEL';
  end if;
  if p_coin_price is null or p_coin_price < 0 then
    raise exception 'INVALID_FRAME_PRICE';
  end if;

  update public.wealth_levels
     set is_in_store = coalesce(p_is_in_store, false),
         coin_price = p_coin_price,
         is_event = coalesce(p_is_event, false),
         event_tag = nullif(trim(coalesce(p_event_tag, '')), '')
   where level = p_level;

  if not found then
    raise exception 'FRAME_LEVEL_NOT_FOUND';
  end if;
end;
$function$;

alter function public.owner_toggle_all_frames_store(boolean)
  set search_path = pg_catalog, public, auth;
alter function public.owner_update_frame_store(integer, boolean, bigint, boolean, text)
  set search_path = pg_catalog, public, auth;
alter function public.process_gift_exp(bigint, bigint, bigint)
  set search_path = pg_catalog, public;
alter function public.calculate_wealth_level(bigint)
  set search_path = pg_catalog, public;
alter function public.sync_talent_level()
  set search_path = pg_catalog, public;

revoke all on function public.owner_toggle_all_frames_store(boolean) from public, anon;
revoke all on function public.owner_update_frame_store(integer, boolean, bigint, boolean, text) from public, anon;
grant execute on function public.owner_toggle_all_frames_store(boolean) to authenticated;
grant execute on function public.owner_update_frame_store(integer, boolean, bigint, boolean, text) to authenticated;

revoke all on function public.play_game_round(text, text, text, boolean, integer, numeric) from public, anon, authenticated;
revoke all on function public.process_gift_exp(bigint, bigint, bigint) from public, anon, authenticated;
revoke all on function public.sync_user_wealth_level() from public, anon, authenticated;
revoke all on function public.apply_gift_receive_talent_exp() from public, anon, authenticated;
revoke all on function public.apply_gift_send_wealth_exp() from public, anon, authenticated;

revoke all on function public.toggle_zoonl_profile_cosmetic(text) from public, anon;
grant execute on function public.toggle_zoonl_profile_cosmetic(text) to authenticated;
revoke all on function public.zoonl_my_lifetime_gift_exp() from public, anon;
grant execute on function public.zoonl_my_lifetime_gift_exp() to authenticated;
revoke all on function public.zoonl_level_for_user(uuid) from public, anon;
grant execute on function public.zoonl_level_for_user(uuid) to authenticated;
