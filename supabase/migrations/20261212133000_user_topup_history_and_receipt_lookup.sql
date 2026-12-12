
CREATE OR REPLACE FUNCTION public.get_my_topup_history()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_rows jsonb;
  v_zoonl_id text;
  v_display_name text;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;

  SELECT zoonl_id, coalesce(display_name, username, 'ZOONL User')
    INTO v_zoonl_id, v_display_name
  FROM public.user_public_profiles
  WHERE user_id = v_uid;

  SELECT coalesce(jsonb_agg(to_jsonb(history_row) ORDER BY history_row.created_at DESC), '[]'::jsonb)
    INTO v_rows
  FROM (
    SELECT
      'manual'::text AS source_type,
      r.id,
      'TOP-' || upper(substr(r.id::text, 1, 8)) AS transaction_number,
      coalesce(nullif(ch.agency_name, ''), nullif(a.agency_name, ''), 'ZOONL LIVE') AS agency_name,
      coalesce(nullif(ch.agency_zoonl_id, ''), nullif(ch.agency_code, ''), '—') AS agency_number,
      coalesce(agent.official_topup_id::text, '—') AS official_agent_id,
      r.coins,
      r.amount_usd,
      r.coins_per_usd,
      CASE
        WHEN r.request_status = 'approved' THEN 'COMPLETED'
        WHEN r.request_status = 'rejected' THEN 'NOT APPROVED'
        ELSE upper(r.request_status)
      END AS status,
      r.created_at,
      r.reviewed_at,
      r.payment_reference,
      v_zoonl_id AS recipient_zoonl_id,
      v_display_name AS recipient_name
    FROM public.manual_topup_requests r
    LEFT JOIN public.manual_topup_payment_channels ch ON ch.id = r.payment_channel_id
    LEFT JOIN public.agencies a ON a.id = ch.agency_id
    LEFT JOIN LATERAL (
      SELECT am.official_topup_id
      FROM public.agency_members am
      WHERE am.agency_id = ch.agency_id
        AND am.is_topup_agent = true
        AND am.member_status = 'active'
      ORDER BY am.joined_at DESC
      LIMIT 1
    ) agent ON true
    WHERE r.user_id = v_uid

    UNION ALL

    SELECT
      'agency'::text AS source_type,
      t.id,
      'TOP-' || upper(substr(t.id::text, 1, 8)) AS transaction_number,
      coalesce(t.agency_name_snapshot, a.agency_name, 'ZOONL LIVE') AS agency_name,
      coalesce(a.agency_code, '—') AS agency_number,
      coalesce(t.official_topup_id::text, '—') AS official_agent_id,
      t.coins,
      t.amount_usd,
      t.coins_per_usd,
      'COMPLETED'::text AS status,
      t.created_at,
      t.created_at AS reviewed_at,
      NULL::text AS payment_reference,
      coalesce(t.receiver_zoonl_id_snapshot, upp.zoonl_id) AS recipient_zoonl_id,
      coalesce(upp.display_name, upp.username, 'ZOONL User') AS recipient_name
    FROM public.topup_agent_transactions t
    LEFT JOIN public.agencies a ON a.id = t.agency_id
    LEFT JOIN public.user_public_profiles upp ON upp.user_id = t.receiver_user_id
    WHERE t.receiver_user_id = v_uid
  ) AS history_row;

  RETURN jsonb_build_object(
    'zoonl_id', v_zoonl_id,
    'display_name', v_display_name,
    'history', v_rows
  );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.get_my_topup_history() TO authenticated;
