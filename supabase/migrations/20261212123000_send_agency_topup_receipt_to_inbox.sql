
-- Put completed agency top-ups in the user's private inbox as a structured top-up message.
-- Do not send a separate push/notification-center entry for this transaction.

CREATE OR REPLACE FUNCTION public.agency_sell_topup_coins(
  p_agency_id uuid,
  p_receiver_zoonl_id text,
  p_coins bigint
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_member public.agency_members%rowtype;
  v_receiver_id uuid;
  v_receiver_name text;
  v_receiver_zoonl_id text;
  v_remaining bigint;
  v_wallet_tx_id uuid;
  v_ledger_id uuid;
  v_agency_name text;
  v_rate numeric(18,2);
  v_amount_usd numeric(18,2);
  v_transaction_number text;
  v_message text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF p_coins IS NULL OR p_coins <= 0 OR p_coins > 1000000000 THEN
    RAISE EXCEPTION 'INVALID_TOPUP_AMOUNT';
  END IF;
  IF length(trim(coalesce(p_receiver_zoonl_id, ''))) < 3 THEN
    RAISE EXCEPTION 'RECIPIENT_ZOONL_ID_REQUIRED';
  END IF;

  SELECT coins_per_usd INTO v_rate
  FROM public.zoonl_earning_settings
  WHERE id = 1;
  IF v_rate IS NULL OR v_rate <= 0 THEN RAISE EXCEPTION 'COIN_RATE_UNAVAILABLE'; END IF;

  SELECT am.* INTO v_member
  FROM public.agency_members am
  JOIN public.agencies a ON a.id = am.agency_id
  WHERE am.agency_id = p_agency_id
    AND am.user_id = v_uid
    AND am.is_topup_agent = true
    AND am.member_status = 'active'
    AND a.agency_status = 'approved'
    AND a.agency_type IN ('topup', 'both')
  FOR UPDATE OF am;
  IF NOT FOUND THEN RAISE EXCEPTION 'TOPUP_AGENT_ACCESS_REQUIRED'; END IF;
  IF coalesce(v_member.topup_balance_coins, 0) < p_coins THEN
    RAISE EXCEPTION 'INSUFFICIENT_TOPUP_STOCK';
  END IF;

  SELECT upp.user_id,
         coalesce(upp.display_name, upp.username, p.display_name, p.username, 'ZOONL User'),
         upp.zoonl_id
    INTO v_receiver_id, v_receiver_name, v_receiver_zoonl_id
  FROM public.user_public_profiles upp
  LEFT JOIN public.profiles p ON p.id = upp.user_id
  WHERE upp.zoonl_id = trim(p_receiver_zoonl_id)
  LIMIT 1;
  IF v_receiver_id IS NULL THEN RAISE EXCEPTION 'RECIPIENT_ZOONL_ID_NOT_FOUND'; END IF;
  IF v_receiver_id = v_uid THEN RAISE EXCEPTION 'CANNOT_TOPUP_SELF'; END IF;

  SELECT agency_name INTO v_agency_name
  FROM public.agencies
  WHERE id = p_agency_id;
  v_amount_usd := round(p_coins::numeric / v_rate, 2);

  UPDATE public.wallets
  SET coins = coins + p_coins, updated_at = now()
  WHERE user_id = v_receiver_id;
  IF NOT FOUND THEN
    INSERT INTO public.wallets(user_id, coins, diamonds)
    VALUES(v_receiver_id, p_coins, 0);
  END IF;

  UPDATE public.agency_members
  SET topup_balance_coins = coalesce(topup_balance_coins, 0) - p_coins
  WHERE id = v_member.id
  RETURNING topup_balance_coins INTO v_remaining;

  INSERT INTO public.wallet_transactions(
    user_id, transaction_type, currency, amount, description
  )
  VALUES(
    v_receiver_id,
    'agency_topup_purchase',
    'coins',
    p_coins,
    'ZOONL LIVE • ' || coalesce(v_agency_name, 'Official Agency') ||
      ' • Agent #' || v_member.official_topup_id::text ||
      ' • ZOONL ID ' || v_receiver_zoonl_id
  )
  RETURNING id INTO v_wallet_tx_id;

  INSERT INTO public.topup_agent_transactions(
    agency_id, agency_member_id, agent_user_id, official_topup_id,
    receiver_user_id, coins, wallet_transaction_id,
    amount_usd, coins_per_usd, agency_name_snapshot, receiver_zoonl_id_snapshot
  )
  VALUES(
    p_agency_id, v_member.id, v_uid, v_member.official_topup_id,
    v_receiver_id, p_coins, v_wallet_tx_id,
    v_amount_usd, v_rate, v_agency_name, v_receiver_zoonl_id
  )
  RETURNING id INTO v_ledger_id;

  v_transaction_number := 'TOP-' || upper(substr(v_ledger_id::text, 1, 8));
  v_message := 'ZOONL LIVE TOP-UP RECEIVED • ZOONL ID ' || v_receiver_zoonl_id ||
    ' • ' || p_coins::text || ' Coins ($' || to_char(v_amount_usd, 'FM999999990.00') ||
    ') • Agency: ' || coalesce(v_agency_name, 'Official Agency') ||
    ' • Agent ID: #' || v_member.official_topup_id::text ||
    ' • Transaction: ' || v_transaction_number ||
    ' • Status: COMPLETED';

  INSERT INTO public.private_messages(
    sender_id, receiver_id, message, message_type, is_read, delivered_at
  )
  VALUES(
    v_uid, v_receiver_id, v_message, 'topup', false, now()
  );

  RETURN jsonb_build_object(
    'success', true,
    'receiver_zoonl_id', v_receiver_zoonl_id,
    'receiver_name', v_receiver_name,
    'receiver_avatar_url', (SELECT avatar_url FROM public.user_public_profiles WHERE user_id = v_receiver_id),
    'coins_credited', p_coins,
    'amount_usd', v_amount_usd,
    'coins_per_usd', v_rate,
    'agency_name', v_agency_name,
    'official_topup_id', v_member.official_topup_id,
    'topup_balance_coins', v_remaining,
    'topup_transaction_id', v_ledger_id,
    'transaction_number', v_transaction_number,
    'wallet_transaction_id', v_wallet_tx_id,
    'status', 'COMPLETED'
  );
END;
$function$;
