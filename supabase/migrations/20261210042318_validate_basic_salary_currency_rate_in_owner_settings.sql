CREATE OR REPLACE FUNCTION public.owner_update_zoonl_earning_settings(p_settings jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare r public.zoonl_earning_settings%rowtype;
  v_salary_amount numeric;
  v_salary_currency text;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  if p_settings is null or jsonb_typeof(p_settings)<>'object' then raise exception 'INVALID_SETTINGS'; end if;
  select basic_salary_amount,basic_salary_currency into v_salary_amount,v_salary_currency
  from public.zoonl_earning_settings where id=1;
  v_salary_amount:=coalesce((p_settings->>'basic_salary_amount')::numeric,v_salary_amount);
  v_salary_currency:=coalesce(nullif(upper(trim(p_settings->>'basic_salary_currency')),''),v_salary_currency);
  if v_salary_amount>0 and not exists(
    select 1 from public.zoonl_payout_currency_rates
    where currency_code=v_salary_currency and enabled=true
  ) then raise exception 'BASIC_SALARY_CURRENCY_NOT_ENABLED'; end if;
  update public.zoonl_earning_settings set
    earning_rules_enabled=coalesce((p_settings->>'earning_rules_enabled')::boolean,earning_rules_enabled),
    grace_period_months=coalesce((p_settings->>'grace_period_months')::integer,grace_period_months),
    valid_days_required=coalesce((p_settings->>'valid_days_required')::integer,valid_days_required),
    minimum_continuous_live_minutes=coalesce((p_settings->>'minimum_continuous_live_minutes')::integer,minimum_continuous_live_minutes),
    daily_sending_threshold_coins=coalesce((p_settings->>'daily_sending_threshold_coins')::bigint,daily_sending_threshold_coins),
    daily_sending_bonus_diamonds=coalesce((p_settings->>'daily_sending_bonus_diamonds')::bigint,daily_sending_bonus_diamonds),
    direct_host_share_percent=coalesce((p_settings->>'direct_host_share_percent')::numeric,direct_host_share_percent),
    cashout_minimum_usd=coalesce((p_settings->>'cashout_minimum_usd')::numeric,cashout_minimum_usd),
    diamonds_per_usd=coalesce((p_settings->>'diamonds_per_usd')::numeric,diamonds_per_usd),
    basic_salary_target_diamonds=coalesce((p_settings->>'basic_salary_target_diamonds')::bigint,basic_salary_target_diamonds),
    basic_salary_amount=coalesce((p_settings->>'basic_salary_amount')::numeric,basic_salary_amount),
    basic_salary_currency=coalesce(nullif(upper(trim(p_settings->>'basic_salary_currency')),''),basic_salary_currency),
    updated_by=auth.uid(),updated_at=now()
  where id=1 returning * into r;
  return jsonb_build_object(
    'earning_rules_enabled',r.earning_rules_enabled,'grace_period_months',r.grace_period_months,
    'valid_days_required',r.valid_days_required,'minimum_continuous_live_minutes',r.minimum_continuous_live_minutes,
    'daily_sending_threshold_coins',r.daily_sending_threshold_coins,'daily_sending_bonus_diamonds',r.daily_sending_bonus_diamonds,
    'direct_host_share_percent',r.direct_host_share_percent,'cashout_minimum_usd',r.cashout_minimum_usd,
    'diamonds_per_usd',r.diamonds_per_usd,'basic_salary_target_diamonds',r.basic_salary_target_diamonds,
    'basic_salary_amount',r.basic_salary_amount,'basic_salary_currency',r.basic_salary_currency,'updated_at',r.updated_at
  );
end;
$function$
;
revoke all on function public.owner_update_zoonl_earning_settings(jsonb) from public,anon,authenticated;
grant execute on function public.owner_update_zoonl_earning_settings(jsonb) to authenticated;
