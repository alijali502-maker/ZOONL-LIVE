
-- Central owner-controlled ZOONL coin purchase rate and auditable agency top-up receipts.
-- Existing balances, memberships, permissions and historical transactions are preserved.

ALTER TABLE public.zoonl_earning_settings
  ADD COLUMN IF NOT EXISTS coins_per_usd numeric(18,2) NOT NULL DEFAULT 4500
  CHECK (coins_per_usd > 0);

ALTER TABLE public.topup_agent_transactions
  ADD COLUMN IF NOT EXISTS amount_usd numeric(18,2),
  ADD COLUMN IF NOT EXISTS coins_per_usd numeric(18,2),
  ADD COLUMN IF NOT EXISTS agency_name_snapshot text,
  ADD COLUMN IF NOT EXISTS receiver_zoonl_id_snapshot text;

ALTER TABLE public.manual_topup_requests
  ADD COLUMN IF NOT EXISTS coins_per_usd numeric(18,2);

-- Historical manual requests used the former 10,000-coin rate.
UPDATE public.manual_topup_requests
SET coins_per_usd = 10000
WHERE coins_per_usd IS NULL;

CREATE OR REPLACE FUNCTION public.get_public_zoonl_coin_rate()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
  v_rate numeric(18,2);
  v_updated_at timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'LOGIN_REQUIRED'; END IF;
  SELECT coins_per_usd, updated_at
    INTO v_rate, v_updated_at
  FROM public.zoonl_earning_settings
  WHERE id = 1;
  IF v_rate IS NULL OR v_rate <= 0 THEN RAISE EXCEPTION 'COIN_RATE_UNAVAILABLE'; END IF;
  RETURN jsonb_build_object(
    'coins_per_usd', v_rate,
    'updated_at', v_updated_at
  );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.get_public_zoonl_coin_rate() TO authenticated;

CREATE OR REPLACE FUNCTION public.get_zoonl_earning_settings()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
  r public.zoonl_earning_settings%rowtype;
  rates jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'LOGIN_REQUIRED'; END IF;
  IF NOT public.is_zoonl_owner() THEN RAISE EXCEPTION 'OWNER_ONLY'; END IF;
  SELECT * INTO r FROM public.zoonl_earning_settings WHERE id = 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'EARNING_SETTINGS_NOT_FOUND'; END IF;
  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'currency_code', currency_code,
        'usd_per_unit', usd_per_unit,
        'enabled', enabled
      ) ORDER BY currency_code
    ),
    '[]'::jsonb
  ) INTO rates
  FROM public.zoonl_payout_currency_rates;

  RETURN jsonb_build_object(
    'earning_rules_enabled', r.earning_rules_enabled,
    'grace_period_months', r.grace_period_months,
    'valid_days_required', r.valid_days_required,
    'minimum_continuous_live_minutes', r.minimum_continuous_live_minutes,
    'daily_sending_threshold_coins', r.daily_sending_threshold_coins,
    'daily_sending_bonus_diamonds', r.daily_sending_bonus_diamonds,
    'direct_host_share_percent', r.direct_host_share_percent,
    'cashout_minimum_usd', r.cashout_minimum_usd,
    'diamonds_per_usd', r.diamonds_per_usd,
    'coins_per_usd', r.coins_per_usd,
    'basic_salary_target_diamonds', r.basic_salary_target_diamonds,
    'basic_salary_amount', r.basic_salary_amount,
    'basic_salary_currency', r.basic_salary_currency,
    'payout_currency_rates', rates,
    'updated_at', r.updated_at
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.owner_update_zoonl_earning_settings(p_settings jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
  r public.zoonl_earning_settings%rowtype;
  v_salary_amount numeric;
  v_salary_currency text;
  v_coins_per_usd numeric(18,2);
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'LOGIN_REQUIRED'; END IF;
  IF NOT public.is_zoonl_owner() THEN RAISE EXCEPTION 'OWNER_ONLY'; END IF;
  IF p_settings IS NULL OR jsonb_typeof(p_settings) <> 'object' THEN
    RAISE EXCEPTION 'INVALID_SETTINGS';
  END IF;

  SELECT basic_salary_amount, basic_salary_currency, coins_per_usd
    INTO v_salary_amount, v_salary_currency, v_coins_per_usd
  FROM public.zoonl_earning_settings
  WHERE id = 1;

  v_salary_amount := coalesce((p_settings->>'basic_salary_amount')::numeric, v_salary_amount);
  v_salary_currency := coalesce(
    nullif(upper(trim(p_settings->>'basic_salary_currency')), ''),
    v_salary_currency
  );
  v_coins_per_usd := coalesce(
    (p_settings->>'coins_per_usd')::numeric,
    v_coins_per_usd
  );

  IF v_coins_per_usd <= 0 OR v_coins_per_usd > 1000000000 THEN
    RAISE EXCEPTION 'INVALID_COIN_RATE';
  END IF;
  IF v_salary_amount > 0 AND NOT EXISTS (
    SELECT 1 FROM public.zoonl_payout_currency_rates
    WHERE currency_code = v_salary_currency AND enabled = true
  ) THEN
    RAISE EXCEPTION 'BASIC_SALARY_CURRENCY_NOT_ENABLED';
  END IF;

  UPDATE public.zoonl_earning_settings SET
    earning_rules_enabled = coalesce((p_settings->>'earning_rules_enabled')::boolean, earning_rules_enabled),
    grace_period_months = coalesce((p_settings->>'grace_period_months')::integer, grace_period_months),
    valid_days_required = coalesce((p_settings->>'valid_days_required')::integer, valid_days_required),
    minimum_continuous_live_minutes = coalesce((p_settings->>'minimum_continuous_live_minutes')::integer, minimum_continuous_live_minutes),
    daily_sending_threshold_coins = coalesce((p_settings->>'daily_sending_threshold_coins')::bigint, daily_sending_threshold_coins),
    daily_sending_bonus_diamonds = coalesce((p_settings->>'daily_sending_bonus_diamonds')::bigint, daily_sending_bonus_diamonds),
    direct_host_share_percent = coalesce((p_settings->>'direct_host_share_percent')::numeric, direct_host_share_percent),
    cashout_minimum_usd = coalesce((p_settings->>'cashout_minimum_usd')::numeric, cashout_minimum_usd),
    diamonds_per_usd = coalesce((p_settings->>'diamonds_per_usd')::numeric, diamonds_per_usd),
    coins_per_usd = v_coins_per_usd,
    basic_salary_target_diamonds = coalesce((p_settings->>'basic_salary_target_diamonds')::bigint, basic_salary_target_diamonds),
    basic_salary_amount = coalesce((p_settings->>'basic_salary_amount')::numeric, basic_salary_amount),
    basic_salary_currency = coalesce(nullif(upper(trim(p_settings->>'basic_salary_currency')), ''), basic_salary_currency),
    updated_by = auth.uid(),
    updated_at = now()
  WHERE id = 1
  RETURNING * INTO r;

  RETURN jsonb_build_object(
    'earning_rules_enabled', r.earning_rules_enabled,
    'grace_period_months', r.grace_period_months,
    'valid_days_required', r.valid_days_required,
    'minimum_continuous_live_minutes', r.minimum_continuous_live_minutes,
    'daily_sending_threshold_coins', r.daily_sending_threshold_coins,
    'daily_sending_bonus_diamonds', r.daily_sending_bonus_diamonds,
    'direct_host_share_percent', r.direct_host_share_percent,
    'cashout_minimum_usd', r.cashout_minimum_usd,
    'diamonds_per_usd', r.diamonds_per_usd,
    'coins_per_usd', r.coins_per_usd,
    'basic_salary_target_diamonds', r.basic_salary_target_diamonds,
    'basic_salary_amount', r.basic_salary_amount,
    'basic_salary_currency', r.basic_salary_currency,
    'updated_at', r.updated_at
  );
END;
$function$;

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
  SET topup_balance_coins = topup_balance_coins - p_coins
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

  INSERT INTO public.user_notifications(
    user_id, title, body, notification_type, related_id, is_read
  )
  VALUES(
    v_receiver_id,
    'ZOONL LIVE • TOP-UP RECEIVED',
    'ZOONL ID ' || v_receiver_zoonl_id || ' received ' ||
      p_coins::text || ' Coins ($' || to_char(v_amount_usd, 'FM999999990.00') ||
      ') from ' || coalesce(v_agency_name, 'Official Agency') ||
      ' • Agent #' || v_member.official_topup_id::text || '.',
    'topup_received',
    v_wallet_tx_id,
    false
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
    'transaction_number', 'TOP-' || upper(substr(v_ledger_id::text, 1, 8)),
    'wallet_transaction_id', v_wallet_tx_id,
    'status', 'COMPLETED'
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_topup_agent_dashboard()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_agents jsonb;
  v_history jsonb;
  v_rate numeric(18,2);
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;

  SELECT coins_per_usd INTO v_rate
  FROM public.zoonl_earning_settings
  WHERE id = 1;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'member_id', am.id,
    'agency_id', a.id,
    'agency_name', a.agency_name,
    'agency_code', a.agency_code,
    'country', a.country,
    'official_topup_id', am.official_topup_id,
    'topup_balance_coins', coalesce(am.topup_balance_coins, 0),
    'official_whatsapp_number', a.official_whatsapp_number,
    'member_status', am.member_status
  ) ORDER BY am.joined_at DESC), '[]'::jsonb)
  INTO v_agents
  FROM public.agency_members am
  JOIN public.agencies a ON a.id = am.agency_id
  WHERE am.user_id = v_uid
    AND am.is_topup_agent = true
    AND am.member_status = 'active'
    AND a.agency_status = 'approved'
    AND a.agency_type IN ('topup', 'both');

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', t.id,
    'transaction_number', 'TOP-' || upper(substr(t.id::text, 1, 8)),
    'agency_id', t.agency_id,
    'agency_name', coalesce(t.agency_name_snapshot, a.agency_name),
    'official_topup_id', t.official_topup_id,
    'receiver_user_id', t.receiver_user_id,
    'receiver_name', coalesce(p.display_name, upp.display_name, upp.username, 'ZOONL User'),
    'receiver_zoonl_id', coalesce(t.receiver_zoonl_id_snapshot, upp.zoonl_id),
    'receiver_avatar_url', upp.avatar_url,
    'coins', t.coins,
    'amount_usd', t.amount_usd,
    'coins_per_usd', t.coins_per_usd,
    'status', 'COMPLETED',
    'created_at', t.created_at
  ) ORDER BY t.created_at DESC), '[]'::jsonb)
  INTO v_history
  FROM public.topup_agent_transactions t
  JOIN public.agencies a ON a.id = t.agency_id
  LEFT JOIN public.profiles p ON p.id = t.receiver_user_id
  LEFT JOIN public.user_public_profiles upp ON upp.user_id = t.receiver_user_id
  WHERE t.agent_user_id = v_uid;

  RETURN jsonb_build_object(
    'agents', v_agents,
    'history', v_history,
    'coins_per_usd', v_rate
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.submit_manual_topup_request(
  p_payment_channel_id uuid,
  p_amount_usd numeric,
  p_payment_reference text,
  p_receipt_path text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth', 'storage'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_coins bigint;
  v_rate numeric(18,2);
  v_channel public.manual_topup_payment_channels%rowtype;
  v_request_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF p_amount_usd IS NULL OR p_amount_usd <> ALL(ARRAY[3,5,10,20,50,100,200,300]::numeric[]) THEN
    RAISE EXCEPTION 'INVALID_TOPUP_PACKAGE';
  END IF;
  IF length(trim(coalesce(p_payment_reference, ''))) < 3 THEN
    RAISE EXCEPTION 'PAYMENT_REFERENCE_REQUIRED';
  END IF;
  IF coalesce(p_receipt_path, '') NOT LIKE v_uid::text || '/%' THEN
    RAISE EXCEPTION 'INVALID_RECEIPT_PATH';
  END IF;

  SELECT coins_per_usd INTO v_rate
  FROM public.zoonl_earning_settings
  WHERE id = 1;
  IF v_rate IS NULL OR v_rate <= 0 THEN RAISE EXCEPTION 'COIN_RATE_UNAVAILABLE'; END IF;

  SELECT * INTO v_channel
  FROM public.manual_topup_payment_channels
  WHERE id = p_payment_channel_id AND is_active = true
  FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'PAYMENT_CHANNEL_UNAVAILABLE'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM storage.objects
    WHERE bucket_id = 'topup-receipts-private' AND name = p_receipt_path
  ) THEN
    RAISE EXCEPTION 'RECEIPT_NOT_FOUND';
  END IF;

  v_coins := round(p_amount_usd * v_rate)::bigint;

  INSERT INTO public.manual_topup_requests(
    user_id, payment_channel_id, amount_usd, coins,
    payment_reference, receipt_path, coins_per_usd
  )
  VALUES(
    v_uid, p_payment_channel_id, p_amount_usd, v_coins,
    trim(p_payment_reference), p_receipt_path, v_rate
  )
  RETURNING id INTO v_request_id;

  RETURN jsonb_build_object(
    'success', true,
    'request_id', v_request_id,
    'amount_usd', p_amount_usd,
    'coins', v_coins,
    'coins_per_usd', v_rate,
    'status', 'pending'
  );
END;
$function$;

