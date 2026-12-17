create or replace function public.submit_manual_topup_request(
  p_payment_channel_id uuid,
  p_amount_usd numeric,
  p_payment_reference text,
  p_receipt_path text
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth', 'storage'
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
  if p_amount_usd not in (3,5,10,20,50,100,150,180,200,250,300) then
    raise exception 'INVALID_TOPUP_PACKAGE';
  end if;
  if length(trim(coalesce(p_payment_reference, ''))) < 3 then
    raise exception 'PAYMENT_REFERENCE_REQUIRED';
  end if;
  if coalesce(p_receipt_path, '') not like v_uid::text || '/%' then
    raise exception 'INVALID_RECEIPT_PATH';
  end if;

  select coins_per_usd into v_rate
  from public.zoonl_earning_settings where id = 1;
  if v_rate is null or v_rate <= 0 then raise exception 'COIN_RATE_UNAVAILABLE'; end if;

  select * into v_channel
  from public.manual_topup_payment_channels
  where id = p_payment_channel_id
    and is_active = true
    and agency_id is null
  for share;
  if not found then raise exception 'PAYMENT_CARD_UNAVAILABLE'; end if;

  if upper(trim(coalesce(v_channel.payment_method,''))) = 'BANK_TRANSFER' then
    if length(trim(coalesce(v_channel.bank_name,''))) < 2
       or length(trim(coalesce(v_channel.iban,''))) < 8
       or length(trim(coalesce(v_channel.account_number,''))) < 3 then
      raise exception 'BANK_CARD_DETAILS_INCOMPLETE';
    end if;
  elsif upper(trim(coalesce(v_channel.payment_method,''))) = 'WALLET' then
    if length(trim(coalesce(v_channel.wallet_name,''))) < 2
       or length(trim(coalesce(v_channel.wallet_number,''))) < 5 then
      raise exception 'WALLET_CARD_DETAILS_INCOMPLETE';
    end if;
  else
    raise exception 'UNSUPPORTED_PAYMENT_CARD';
  end if;

  if not exists (
    select 1 from storage.objects
    where bucket_id = 'topup-receipts-private' and name = p_receipt_path
  ) then
    raise exception 'RECEIPT_NOT_FOUND';
  end if;

  v_base := round(p_amount_usd * v_rate)::bigint;
  select * into v_offer from public.zoonl_topup_offer_settings where id = true;
  if found and v_offer.is_enabled
     and (v_offer.starts_at is null or v_offer.starts_at <= now())
     and (v_offer.ends_at is null or v_offer.ends_at >= now()) then
    if v_base >= v_offer.tier_3_min_coins then
      v_bonus_percent := v_offer.tier_3_bonus_percent;
    elsif v_base >= v_offer.tier_2_min_coins then
      v_bonus_percent := v_offer.tier_2_bonus_percent;
    elsif v_base >= v_offer.tier_1_min_coins then
      v_bonus_percent := v_offer.tier_1_bonus_percent;
    end if;
  end if;
  v_bonus := round(v_base * v_bonus_percent / 100)::bigint;
  v_total := v_base + v_bonus;

  insert into public.manual_topup_requests(
    user_id, payment_channel_id, amount_usd, coins, payment_reference, receipt_path,
    coins_per_usd, base_coins, bonus_percent, bonus_coins
  ) values (
    v_uid, p_payment_channel_id, p_amount_usd, v_total, trim(p_payment_reference),
    p_receipt_path, v_rate, v_base, v_bonus_percent, v_bonus
  ) returning id into v_request_id;

  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(
    v_uid,
    'ZOONL LIVE • OFFICIAL TOP-UP',
    'Your payment proof was received. Status: WAITING FOR VERIFICATION. Coins will be credited after approval.',
    'official_topup_pending',
    v_request_id,
    false
  );

  return jsonb_build_object(
    'success', true, 'request_id', v_request_id, 'amount_usd', p_amount_usd,
    'base_coins', v_base, 'bonus_percent', v_bonus_percent,
    'bonus_coins', v_bonus, 'coins', v_total,
    'coins_per_usd', v_rate, 'status', 'pending'
  );
end;
$function$;

revoke all on function public.submit_manual_topup_request(uuid,numeric,text,text) from public, anon;
grant execute on function public.submit_manual_topup_request(uuid,numeric,text,text) to authenticated;
