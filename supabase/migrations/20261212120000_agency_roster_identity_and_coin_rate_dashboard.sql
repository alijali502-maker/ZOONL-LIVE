
-- Add profile identity fields and the current global coin rate to existing agency dashboard RPCs.
CREATE OR REPLACE FUNCTION public.get_my_agency_dashboard()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_rate numeric(18,2);
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  SELECT coins_per_usd INTO v_rate FROM public.zoonl_earning_settings WHERE id = 1;

  RETURN jsonb_build_object(
    'coins_per_usd', v_rate,
    'agencies', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', a.id,
        'agency_name', a.agency_name,
        'agency_code', a.agency_code,
        'agency_status', a.agency_status,
        'agency_type', a.agency_type,
        'created_at', a.created_at,
        'agency_zoonl_id', owner_public.zoonl_id,
        'contact_details', a.contact_details,
        'country', a.country,
        'official_topup_number', a.official_topup_number,
        'official_whatsapp_number', a.official_whatsapp_number,
        'is_topup_agent', coalesce(my_member.is_topup_agent, false),
        'official_topup_id', my_member.official_topup_id,
        'topup_balance_coins', coalesce(my_member.topup_balance_coins, 0),
        'topup_member_id', my_member.id,
        'member_count', (
          SELECT count(*) FROM public.agency_members am
          WHERE am.agency_id = a.id AND am.member_status = 'active'
        ),
        'earnings_by_currency', CASE WHEN a.owner_id = v_uid THEN coalesce((
          SELECT jsonb_object_agg(currency, jsonb_build_object(
            'gross_earnings', gross_earnings,
            'agency_commission', agency_commission,
            'host_earnings', host_earnings
          ))
          FROM (
            SELECT se.currency,
              sum(se.gross_amount) AS gross_earnings,
              sum(se.agency_commission) AS agency_commission,
              sum(se.streamer_amount) AS host_earnings
            FROM public.streamer_earnings se
            WHERE se.agency_id = a.id
            GROUP BY se.currency
          ) currency_totals
        ), '{}'::jsonb) ELSE '{}'::jsonb END
      ) ORDER BY a.created_at DESC)
      FROM public.agencies a
      LEFT JOIN public.user_public_profiles owner_public ON owner_public.user_id = a.owner_id
      LEFT JOIN public.agency_members my_member
        ON my_member.agency_id = a.id AND my_member.user_id = v_uid
      WHERE a.agency_status = 'approved'
        AND (
          a.owner_id = v_uid
          OR (my_member.user_id = v_uid AND my_member.is_topup_agent = true AND my_member.member_status = 'active')
        )
    ), '[]'::jsonb),
    'members', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'agency_id', a.id,
        'agency_name', a.agency_name,
        'user_id', am.user_id,
        'display_name', coalesce(upp.display_name, p.display_name, p.username, 'ZOONL Host'),
        'avatar_url', coalesce(upp.avatar_url, p.avatar_url),
        'country', coalesce(upp.country, p.country),
        'zoonl_id', upp.zoonl_id,
        'member_role', am.member_role,
        'member_status', am.member_status,
        'joined_at', am.joined_at,
        'is_topup_agent', am.is_topup_agent,
        'official_topup_id', am.official_topup_id,
        'topup_balance_coins', coalesce(am.topup_balance_coins, 0),
        'member_id', am.id
      ) ORDER BY am.joined_at DESC)
      FROM public.agency_members am
      JOIN public.agencies a
        ON a.id = am.agency_id
       AND a.owner_id = v_uid
       AND a.agency_status = 'approved'
      LEFT JOIN public.profiles p ON p.id = am.user_id
      LEFT JOIN public.user_public_profiles upp ON upp.user_id = am.user_id
      WHERE am.member_status IN ('active', 'pending')
    ), '[]'::jsonb)
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_my_agency_earning_report(
  p_agency_id uuid,
  p_month_start date DEFAULT (date_trunc('month'::text, now()))::date
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
DECLARE
  uid uuid := auth.uid();
  m_start date := date_trunc('month', coalesce(p_month_start, current_date)::timestamp)::date;
  m_end date;
  ag public.agencies%rowtype;
  hosts jsonb;
  totals jsonb;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'LOGIN_REQUIRED'; END IF;
  SELECT * INTO ag FROM public.agencies WHERE id = p_agency_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'AGENCY_NOT_FOUND'; END IF;
  IF ag.owner_id <> uid
     AND NOT public.is_zoonl_owner()
     AND NOT public.is_zoonl_admin_allowed('manage_agencies') THEN
    RAISE EXCEPTION 'PERMISSION_DENIED';
  END IF;
  m_end := (m_start + interval '1 month')::date;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'user_id', am.user_id,
    'display_name', coalesce(upp.display_name, p.display_name, p.username, 'ZOONL Host'),
    'avatar_url', coalesce(upp.avatar_url, p.avatar_url),
    'zoonl_id', upp.zoonl_id,
    'country', coalesce(upp.country, p.country),
    'member_status', am.member_status,
    'joined_at', am.joined_at,
    'daily_diamonds', coalesce((
      SELECT sum(l.streamer_diamonds)
      FROM public.zoonl_earning_ledger l
      WHERE l.user_id = am.user_id
        AND l.agency_id = p_agency_id
        AND l.event_type IN ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment')
        AND l.source_date = (now() AT TIME ZONE 'UTC')::date
    ), 0),
    'monthly_gross_diamonds', coalesce((
      SELECT sum(l.gross_diamonds)
      FROM public.zoonl_earning_ledger l
      WHERE l.user_id = am.user_id
        AND l.agency_id = p_agency_id
        AND l.event_type IN ('gift_earning','gift_earning_legacy','daily_sending_bonus','earning_adjustment')
        AND l.created_at >= m_start::timestamptz AND l.created_at < m_end::timestamptz
    ), 0),
    'monthly_agency_commission_diamonds', coalesce((
      SELECT sum(l.agency_commission_diamonds)
      FROM public.zoonl_earning_ledger l
      WHERE l.user_id = am.user_id
        AND l.agency_id = p_agency_id
        AND l.event_type IN ('gift_earning','gift_earning_legacy','daily_sending_bonus','earning_adjustment')
        AND l.created_at >= m_start::timestamptz AND l.created_at < m_end::timestamptz
    ), 0),
    'monthly_host_earning_diamonds', coalesce((
      SELECT sum(l.streamer_diamonds)
      FROM public.zoonl_earning_ledger l
      WHERE l.user_id = am.user_id
        AND l.agency_id = p_agency_id
        AND l.event_type IN ('gift_earning','gift_earning_legacy','daily_sending_bonus','earning_adjustment')
        AND l.created_at >= m_start::timestamptz AND l.created_at < m_end::timestamptz
    ), 0),
    'daily_records', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'date', d.source_date,
        'gross_diamonds', d.gross_amount,
        'agency_commission_diamonds', d.commission_amount,
        'host_earning_diamonds', d.host_amount
      ) ORDER BY d.source_date DESC)
      FROM (
        SELECT l.source_date,
          sum(l.gross_diamonds)::bigint AS gross_amount,
          sum(l.agency_commission_diamonds)::bigint AS commission_amount,
          sum(l.streamer_diamonds)::bigint AS host_amount
        FROM public.zoonl_earning_ledger l
        WHERE l.user_id = am.user_id
          AND l.agency_id = p_agency_id
          AND l.event_type IN ('gift_earning','gift_earning_legacy','daily_sending_bonus','earning_adjustment')
          AND l.source_date >= m_start AND l.source_date < m_end
        GROUP BY l.source_date
      ) d
    ), '[]'::jsonb)
  ) ORDER BY am.joined_at DESC), '[]'::jsonb)
  INTO hosts
  FROM public.agency_members am
  LEFT JOIN public.profiles p ON p.id = am.user_id
  LEFT JOIN public.user_public_profiles upp ON upp.user_id = am.user_id
  WHERE am.agency_id = p_agency_id
    AND am.member_status IN ('active', 'pending');

  SELECT jsonb_build_object(
    'gross_diamonds', coalesce(sum(gross_diamonds), 0),
    'agency_commission_diamonds', coalesce(sum(agency_commission_diamonds), 0),
    'host_earning_diamonds', coalesce(sum(streamer_diamonds), 0)
  )
  INTO totals
  FROM public.zoonl_earning_ledger
  WHERE agency_id = p_agency_id
    AND event_type IN ('gift_earning','gift_earning_legacy','daily_sending_bonus','basic_salary','earning_adjustment')
    AND created_at >= m_start::timestamptz AND created_at < m_end::timestamptz;

  RETURN jsonb_build_object(
    'agency_id', ag.id,
    'agency_name', ag.agency_name,
    'agency_code', ag.agency_code,
    'agency_status', ag.agency_status,
    'commission_percent', ag.commission_percent,
    'month_start', m_start,
    'month_end', m_end,
    'totals', totals,
    'hosts', hosts
  );
END;
$function$;
