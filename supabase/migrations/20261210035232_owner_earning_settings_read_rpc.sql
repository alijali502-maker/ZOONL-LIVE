create or replace function public.get_zoonl_earning_settings()
returns jsonb
language plpgsql
security definer
set search_path=pg_catalog,public,auth
as $$
declare r public.zoonl_earning_settings%rowtype;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;
  select * into r from public.zoonl_earning_settings where id=1;
  if not found then raise exception 'EARNING_SETTINGS_NOT_FOUND'; end if;
  return jsonb_build_object(
    'earning_rules_enabled',r.earning_rules_enabled,
    'grace_period_months',r.grace_period_months,
    'valid_days_required',r.valid_days_required,
    'minimum_continuous_live_minutes',r.minimum_continuous_live_minutes,
    'daily_sending_threshold_coins',r.daily_sending_threshold_coins,
    'daily_sending_bonus_diamonds',r.daily_sending_bonus_diamonds,
    'direct_host_share_percent',r.direct_host_share_percent,
    'cashout_minimum_usd',r.cashout_minimum_usd,
    'diamonds_per_usd',r.diamonds_per_usd,
    'basic_salary_target_diamonds',r.basic_salary_target_diamonds,
    'basic_salary_amount',r.basic_salary_amount,
    'basic_salary_currency',r.basic_salary_currency,
    'updated_at',r.updated_at
  );
end;
$$;
revoke all on function public.get_zoonl_earning_settings() from public,anon,authenticated;
grant execute on function public.get_zoonl_earning_settings() to authenticated;
