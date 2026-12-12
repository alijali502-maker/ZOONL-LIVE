
-- Owner/admin reviewed manual top-ups also produce a structured private inbox receipt.
-- Existing permission checks, admin limits, wallet credit and request states are preserved.

CREATE OR REPLACE FUNCTION public.owner_review_manual_topup_request(
  p_request_id uuid,
  p_decision text,
  p_review_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_request public.manual_topup_requests%rowtype;
  v_channel public.manual_topup_payment_channels%rowtype;
  v_owner boolean;
  v_admin boolean;
  v_max bigint;
  v_daily bigint;
  v_used bigint;
  v_decision text := lower(trim(coalesce(p_decision, '')));
  v_source_label text;
  v_zoonl_id text;
  v_wallet_tx_id uuid;
  v_transaction_number text;
  v_message text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  v_owner := public.is_zoonl_owner();
  v_admin := public.is_zoonl_admin_allowed('manage_topups');
  IF NOT v_owner AND NOT v_admin THEN RAISE EXCEPTION 'TOPUP_REVIEW_NOT_ALLOWED'; END IF;
  IF v_decision NOT IN ('approved', 'rejected') THEN RAISE EXCEPTION 'INVALID_DECISION'; END IF;

  SELECT * INTO v_request
  FROM public.manual_topup_requests
  WHERE id = p_request_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'TOPUP_REQUEST_NOT_FOUND'; END IF;
  IF v_request.request_status <> 'pending' THEN RAISE EXCEPTION 'TOPUP_REQUEST_ALREADY_REVIEWED'; END IF;

  SELECT * INTO v_channel
  FROM public.manual_topup_payment_channels
  WHERE id = v_request.payment_channel_id;

  SELECT zoonl_id INTO v_zoonl_id
  FROM public.user_public_profiles
  WHERE user_id = v_request.user_id;

  v_source_label := CASE WHEN v_owner THEN 'Owner' ELSE 'Authorized Admin' END;
  v_transaction_number := 'TOP-' || upper(substr(p_request_id::text, 1, 8));

  IF v_decision = 'approved' THEN
    IF NOT v_owner THEN
      SELECT max_coins_per_transaction, daily_coin_limit
        INTO v_max, v_daily
      FROM public.owner_admin_permissions
      WHERE admin_user_id = v_uid
        AND permission_key = 'manage_topups'
        AND is_allowed = true;
      IF v_max IS NULL OR v_request.coins > v_max THEN
        RAISE EXCEPTION 'ADMIN_TRANSACTION_LIMIT_EXCEEDED';
      END IF;

      INSERT INTO public.admin_topup_usage(admin_user_id, usage_date, coins_added)
      VALUES(v_uid, current_date, v_request.coins)
      ON CONFLICT(admin_user_id, usage_date) DO UPDATE
        SET coins_added = public.admin_topup_usage.coins_added + excluded.coins_added,
            updated_at = now()
        WHERE public.admin_topup_usage.coins_added + excluded.coins_added <= v_daily
      RETURNING coins_added INTO v_used;
      IF v_used IS NULL THEN RAISE EXCEPTION 'ADMIN_DAILY_LIMIT_EXCEEDED'; END IF;
    END IF;

    INSERT INTO public.wallets(user_id, coins, diamonds)
    VALUES(v_request.user_id, v_request.coins, 0)
    ON CONFLICT(user_id) DO UPDATE
      SET coins = public.wallets.coins + excluded.coins,
          updated_at = now();

    INSERT INTO public.wallet_transactions(
      user_id, transaction_type, currency, amount, reference_id, description
    )
    VALUES(
      v_request.user_id,
      'manual_topup',
      'coins',
      v_request.coins,
      p_request_id,
      'ZOONL LIVE • OFFICIAL TOP-UP • ' ||
        coalesce(nullif(v_channel.agency_name, ''), 'ZOONL LIVE') ||
        ' • ZOONL ID ' || coalesce(v_zoonl_id, '—')
    )
    RETURNING id INTO v_wallet_tx_id;

    v_message := 'ZOONL LIVE TOP-UP RECEIVED • ZOONL ID ' ||
      coalesce(v_zoonl_id, '—') || ' • ' || v_request.coins::text ||
      ' Coins ($' || to_char(v_request.amount_usd, 'FM999999990.00') ||
      ') • Source: ' || v_source_label ||
      ' • Agency: ' || coalesce(nullif(v_channel.agency_name, ''), 'ZOONL LIVE') ||
      ' • Agency ID: ' || coalesce(nullif(v_channel.agency_zoonl_id, ''), '—') ||
      ' • Transaction: ' || v_transaction_number ||
      ' • Status: COMPLETED';

    INSERT INTO public.private_messages(
      sender_id, receiver_id, message, message_type, is_read, delivered_at
    )
    VALUES(v_uid, v_request.user_id, v_message, 'topup', false, now());
  ELSE
    v_message := 'ZOONL LIVE TOP-UP UPDATE • ZOONL ID ' ||
      coalesce(v_zoonl_id, '—') ||
      ' • Transaction: ' || v_transaction_number ||
      ' • Status: NOT APPROVED' ||
      CASE WHEN nullif(trim(p_review_note), '') IS NULL
        THEN ''
        ELSE ' • Note: ' || trim(p_review_note)
      END;

    INSERT INTO public.private_messages(
      sender_id, receiver_id, message, message_type, is_read, delivered_at
    )
    VALUES(v_uid, v_request.user_id, v_message, 'topup', false, now());
  END IF;

  UPDATE public.manual_topup_requests
  SET request_status = v_decision,
      reviewed_by = v_uid,
      reviewed_at = now(),
      review_note = coalesce(nullif(trim(p_review_note), ''), review_note)
  WHERE id = p_request_id;

  RETURN jsonb_build_object(
    'success', true,
    'request_id', p_request_id,
    'status', v_decision,
    'coins_credited', CASE WHEN v_decision = 'approved' THEN v_request.coins ELSE 0 END,
    'amount_usd', v_request.amount_usd,
    'coins_per_usd', v_request.coins_per_usd,
    'transaction_number', v_transaction_number,
    'wallet_transaction_id', v_wallet_tx_id
  );
END;
$function$;
