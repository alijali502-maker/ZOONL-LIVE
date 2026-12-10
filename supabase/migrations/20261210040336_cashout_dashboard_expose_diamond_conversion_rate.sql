CREATE OR REPLACE FUNCTION public.get_my_cashout_dashboard()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$;
declare
  uid uuid:=auth.uid();
  dash jsonb;
  w bigint:=0;
  rates jsonb;
  wallets_json jsonb;
  conversions jsonb;
  withdrawals jsonb;
  agency jsonb;
  has_password boolean:=false;
  reset_at timestamptz;
  host_ok boolean:=false;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  dash:=public.get_my_earning_dashboard(date_trunc('month',now())::date);
  select coalesce(diamonds,0) into w from public.wallets where user_id=uid;
  w:=coalesce(w,0);
  select exists(select 1 from public.zoonl_cashout_credentials where user_id=uid),
         (select reset_requested_at from public.zoonl_cashout_credentials where user_id=uid)
    into has_password,reset_at;
  select exists(select 1 from public.host_applications a where a.user_id=uid and a.application_status='approved')
     and exists(select 1 from public.host_verification_submissions h where h.user_id=uid and h.verification_status='approved' and h.date_of_birth<=(current_date-interval '18 years')::date)
    into host_ok;
  select coalesce(jsonb_agg(jsonb_build_object('currency_code',currency_code,'usd_per_unit',usd_per_unit) order by currency_code),'[]'::jsonb)
    into rates from public.zoonl_payout_currency_rates where enabled=true;
  select coalesce(jsonb_agg(jsonb_build_object('currency_code',currency_code,'balance',balance) order by currency_code),'[]'::jsonb)
    into wallets_json from public.zoonl_currency_wallets where user_id=uid;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'diamonds_spent',diamonds_spent,'usd_equivalent',usd_equivalent,'currency_code',currency_code,'currency_amount',currency_amount,'created_at',created_at) order by created_at desc),'[]'::jsonb)
    into conversions from (select * from public.zoonl_cashout_conversions where user_id=uid order by created_at desc limit 20) c;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'amount',amount,'currency',currency,'payout_method',payout_method,'request_status',request_status,'admin_note',admin_note,'provider_reference',provider_reference,'created_at',created_at,'paid_at',paid_at) order by created_at desc),'[]'::jsonb)
    into withdrawals from (select * from public.withdrawal_requests where user_id=uid order by created_at desc limit 20) wr;
  select jsonb_build_object('agency_id',a.id,'agency_name',a.agency_name,'agency_code',a.agency_code,'commission_percent',a.commission_percent)
    into agency
  from public.agency_members am join public.agencies a on a.id=am.agency_id
  where am.user_id=uid and am.member_status='active' and a.agency_status='approved'
  order by am.joined_at desc limit 1;
  return jsonb_build_object(
    'has_password',has_password,'password_reset_requested_at',reset_at,'adult_host_approved',host_ok,
    'diamonds_balance',w,'cashout_minimum_usd',dash->'cashout_minimum_usd',
    'minimum_cashout_diamonds',dash->'minimum_cashout_diamonds',
    'diamonds_per_usd',dash->'diamonds_per_usd',
    'rules_enforced',dash->'rules_enforced','valid_days',dash->'valid_days',
    'valid_days_required',dash->'valid_days_required','grace_period_active',dash->'grace_period_active',
    'currency_rates',rates,'currency_wallets',wallets_json,
    'conversions',conversions,'withdrawal_history',withdrawals,'agency',agency
  );
end;
$function$;
