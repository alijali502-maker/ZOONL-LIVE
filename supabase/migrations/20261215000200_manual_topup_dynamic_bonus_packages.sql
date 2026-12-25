-- Apply the live manual top-up offer calculation to the repository migration history.
create or replace function public.submit_manual_topup_request(
  p_payment_channel_id uuid,
  p_amount_usd numeric,
  p_payment_reference text,
  p_receipt_path text
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog','public','auth','storage'
as $function$
declare
  v_uid uuid := auth.uid();
  v_base bigint;
  v_bonus bigint := 0;
  v_total bigint;
  v_bonus_percent numeric(5,2) := 0;
  v_rate numeric(18,2);
  v_channel public.manual_topup_payment_channels%rowtype;
  v_request_id uuid;
  v_offer public.zoonl_topup_offer_settings%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_amount_usd is null or p_amount_usd < 1 or p_amount_usd > 300
     or p_amount_usd <> trunc(p_amount_usd) then raise exception 'INVALID_TOPUP_PACKAGE'; end if;
  if length(trim(coalesce(p_payment_reference, ''))) < 3 then raise exception 'PAYMENT_REFERENCE_REQUIRED'; end if;
  if coalesce(p_receipt_path, '') not like v_uid::text || '/%' then raise exception 'INVALID_RECEIPT_PATH'; end if;
  select coins_per_usd into v_rate from public.zoonl_earning_settings where id = 1;
  if v_rate is null or v_rate <= 0 then raise exception 'COIN_RATE_UNAVAILABLE'; end if;
  select * into v_channel from public.manual_topup_payment_channels
    where id = p_payment_channel_id and is_active = true for share;
  if not found then raise exception 'PAYMENT_CHANNEL_UNAVAILABLE'; end if;
  if not exists (select 1 from storage.objects where bucket_id='topup-receipts-private' and name=p_receipt_path) then
    raise exception 'RECEIPT_NOT_FOUND';
  end if;
  v_base := round(p_amount_usd * v_rate)::bigint;
  select * into v_offer from public.zoonl_topup_offer_settings where id=true;
  if found and v_offer.is_enabled and (v_offer.starts_at is null or v_offer.starts_at<=now())
     and (v_offer.ends_at is null or v_offer.ends_at>=now()) then
    if v_base>=v_offer.tier_3_min_coins then v_bonus_percent:=v_offer.tier_3_bonus_percent;
    elsif v_base>=v_offer.tier_2_min_coins then v_bonus_percent:=v_offer.tier_2_bonus_percent;
    elsif v_base>=v_offer.tier_1_min_coins then v_bonus_percent:=v_offer.tier_1_bonus_percent; end if;
  end if;
  v_bonus:=round(v_base*v_bonus_percent/100)::bigint;
  v_total:=v_base+v_bonus;
  insert into public.manual_topup_requests(user_id,payment_channel_id,amount_usd,coins,payment_reference,receipt_path,coins_per_usd,base_coins,bonus_percent,bonus_coins)
  values(v_uid,p_payment_channel_id,p_amount_usd,v_total,trim(p_payment_reference),p_receipt_path,v_rate,v_base,v_bonus_percent,v_bonus)
  returning id into v_request_id;
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(v_uid,'Manual Top-up Request Received','Base: '||v_base::text||' • Bonus: '||v_bonus_percent::text||'% (+'||v_bonus::text||') • Total pending: '||v_total::text||' Coins. Credits appear after Owner approval.','manual_topup_pending',v_request_id,false);
  return jsonb_build_object('success',true,'request_id',v_request_id,'amount_usd',p_amount_usd,'base_coins',v_base,'bonus_percent',v_bonus_percent,'bonus_coins',v_bonus,'coins',v_total,'coins_per_usd',v_rate,'status','pending');
end;
$function$;
