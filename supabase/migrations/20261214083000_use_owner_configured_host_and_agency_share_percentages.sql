-- Keep the live host and agency split tied to Owner-controlled percentage settings.

CREATE OR REPLACE FUNCTION public.apply_zoonl_earning_ledger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare
  s public.zoonl_earning_settings%rowtype;
  a_id uuid;
  commission_pct numeric:=0;
  gross_coins bigint:=greatest(coalesce(new.creator_remuneration_earned,0),0);
  commission_coins bigint:=0;
  host_coins bigint:=0;
  platform_coins bigint:=0;
  gross_diamonds bigint:=0;
  commission_diamonds bigint:=0;
  host_diamonds bigint:=0;
  platform_diamonds bigint:=0;
  gross_usd numeric(18,2):=0;
  commission_usd numeric(18,2):=0;
  host_usd numeric(18,2):=0;
  platform_usd numeric(18,2):=0;
  ledger_id uuid;
  bonus_id uuid;
  event_day date:=(new.created_at at time zone 'UTC')::date;
  daily_coins bigint:=0;
begin
  if new.project_name<>'ZOONL LIVE' or new.status<>'ZOONL_LIVE_COMPLETED'
     or new.receiver_id is null or gross_coins<=0 then return new; end if;

  select * into s from public.zoonl_earning_settings where id=1;
  if coalesce(s.coins_per_usd,0)<=0 or coalesce(s.diamonds_per_usd,0)<=0 then
    raise exception 'ZOONL_CURRENCY_RATES_INVALID';
  end if;

  select ag.id,greatest(0,least(100,coalesce(ag.commission_percent,10)))
    into a_id,commission_pct
  from public.agency_members am
  join public.agencies ag on ag.id=am.agency_id
  where am.user_id=new.receiver_id and am.member_status='active'
    and am.joined_at<=new.created_at and ag.agency_status='approved'
    and ag.agency_type in ('streamer','both')
  order by am.joined_at desc limit 1;
  if coalesce(s.direct_host_share_percent,70)<0 or coalesce(s.direct_host_share_percent,70)>100 then
    raise exception 'HOST_SHARE_PERCENT_INVALID';
  end if;

  if a_id is not null then
    if commission_pct+coalesce(s.direct_host_share_percent,70)>100 then
      raise exception 'HOST_AND_AGENCY_SHARES_EXCEED_100';
    end if;
    commission_coins:=round(gross_coins*commission_pct/100.0)::bigint;
    host_coins:=round(gross_coins*coalesce(s.direct_host_share_percent,70)/100.0)::bigint;
    platform_coins:=greatest(0,gross_coins-host_coins-commission_coins);
  else
    commission_pct:=0;
    commission_coins:=0;
    host_coins:=round(gross_coins*coalesce(s.direct_host_share_percent,70)/100.0)::bigint;
    platform_coins:=greatest(0,gross_coins-host_coins);
  end if;

  gross_usd:=round(gross_coins::numeric/s.coins_per_usd,2);
  commission_usd:=round(commission_coins::numeric/s.coins_per_usd,2);
  host_usd:=round(host_coins::numeric/s.coins_per_usd,2);
  platform_usd:=round(platform_coins::numeric/s.coins_per_usd,2);

  gross_diamonds:=round(gross_coins::numeric/s.coins_per_usd*s.diamonds_per_usd)::bigint;
  commission_diamonds:=round(commission_coins::numeric/s.coins_per_usd*s.diamonds_per_usd)::bigint;
  host_diamonds:=least(
    round(host_coins::numeric/s.coins_per_usd*s.diamonds_per_usd)::bigint,
    greatest(0,gross_diamonds-commission_diamonds)
  );
  platform_diamonds:=greatest(0,gross_diamonds-commission_diamonds-host_diamonds);

  insert into public.zoonl_earning_ledger(
    user_id,agency_id,event_type,source_transaction_id,source_date,
    gross_diamonds,agency_commission_diamonds,streamer_diamonds,
    platform_retained_diamonds,metadata,created_at
  ) values(
    new.receiver_id,a_id,'gift_earning',new.id,event_day,
    gross_diamonds,commission_diamonds,host_diamonds,platform_diamonds,
    jsonb_build_object(
      'gift_code',new.zoonl_gift_code,'gift_name',new.zoonl_gift_name,
      'coins_spent',new.coins_spent,
      'creator_remuneration_coins',gross_coins,
      'agency_commission_coins',commission_coins,
      'streamer_coins',host_coins,'platform_retained_coins',platform_coins,
      'coins_per_usd',s.coins_per_usd,'diamonds_per_usd',s.diamonds_per_usd,
      'gross_usd',gross_usd,'agency_commission_usd',commission_usd,
      'streamer_usd',host_usd,'platform_retained_usd',platform_usd,
      'agency_commission_percent',commission_pct,
      'direct_host_share_percent',s.direct_host_share_percent,
      'host_share_percent',s.direct_host_share_percent,
      'platform_share_percent',greatest(0,100-coalesce(s.direct_host_share_percent,70)-commission_pct),
      'currency_units_corrected',true
    ),new.created_at
  ) on conflict do nothing returning id into ledger_id;

  if ledger_id is not null then
    insert into public.wallets(user_id) values(new.receiver_id) on conflict(user_id) do nothing;
    update public.wallets set diamonds=diamonds+host_diamonds,updated_at=now()
    where user_id=new.receiver_id;

    insert into public.wallet_transactions(
      user_id,transaction_type,currency,amount,reference_id,description,created_at
    ) values(
      new.receiver_id,'gift_earning','diamonds',host_diamonds,ledger_id,
      'ZOONL LIVE gift earning • '||gross_coins::text||
        ' creator Coins • Host 70% net '||host_usd::text||' USD',new.created_at
    );

    insert into public.streamer_earnings(
      streamer_id,agency_id,source_type,gross_amount,agency_commission,
      streamer_amount,currency,reference_id,created_at
    ) values(
      new.receiver_id,a_id,'gift',gross_diamonds,commission_diamonds,
      host_diamonds,'DIAMOND',ledger_id,new.created_at
    );
  end if;

  select coalesce(sum(t.coins_spent),0)::bigint into daily_coins
  from public.zoonl_live_gift_transactions t
  where t.project_name='ZOONL LIVE' and t.status='ZOONL_LIVE_COMPLETED'
    and t.receiver_id=new.receiver_id
    and t.created_at>=(event_day::timestamp at time zone 'UTC')
    and t.created_at<((event_day+1)::timestamp at time zone 'UTC');

  if daily_coins>=coalesce(s.daily_sending_threshold_coins,2000000)
     and coalesce(s.daily_sending_bonus_diamonds,0)>0 then
    insert into public.zoonl_earning_ledger(
      user_id,agency_id,event_type,source_date,gross_diamonds,
      agency_commission_diamonds,streamer_diamonds,platform_retained_diamonds,metadata
    ) values(
      new.receiver_id,a_id,'daily_sending_bonus',event_day,
      s.daily_sending_bonus_diamonds,0,s.daily_sending_bonus_diamonds,0,
      jsonb_build_object('daily_sending_coins',daily_coins,
        'threshold_coins',s.daily_sending_threshold_coins)
    ) on conflict do nothing returning id into bonus_id;

    if bonus_id is not null then
      update public.wallets set diamonds=diamonds+s.daily_sending_bonus_diamonds,updated_at=now()
      where user_id=new.receiver_id;
      insert into public.wallet_transactions(
        user_id,transaction_type,currency,amount,reference_id,description
      ) values(
        new.receiver_id,'daily_sending_bonus','diamonds',
        s.daily_sending_bonus_diamonds,bonus_id,'ZOONL LIVE daily sending bonus'
      );
      insert into public.streamer_earnings(
        streamer_id,agency_id,source_type,gross_amount,agency_commission,
        streamer_amount,currency,reference_id
      ) values(
        new.receiver_id,a_id,'bonus',s.daily_sending_bonus_diamonds,0,
        s.daily_sending_bonus_diamonds,'DIAMOND',bonus_id
      );
      insert into public.user_notifications(
        user_id,title,body,notification_type,related_id,is_read
      ) values(
        new.receiver_id,'Daily Sending Bonus Awarded',
        'You reached the daily sending target and received '||
          s.daily_sending_bonus_diamonds::text||' Diamonds.',
        'earning_bonus',bonus_id,false
      );
    end if;
  end if;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.get_my_cashout_dashboard()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare
  uid uuid:=auth.uid();
  dash jsonb;
  w bigint:=0;
  rates jsonb;
  wallets_json jsonb;
  conversions jsonb;
  withdrawals jsonb;
  currency_transactions jsonb;
  agency jsonb;
  has_password boolean:=false;
  reset_at timestamptz;
  host_ok boolean:=false;
  adult_verified boolean:=false;
  agency_owner_ok boolean:=false;
begin
  if uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  dash:=public.get_my_earning_dashboard(date_trunc('month',now())::date);
  select coalesce(diamonds,0) into w from public.wallets where user_id=uid;
  w:=coalesce(w,0);
  select exists(select 1 from public.zoonl_cashout_credentials where user_id=uid),
    (select reset_requested_at from public.zoonl_cashout_credentials where user_id=uid)
    into has_password,reset_at;
  select exists(select 1 from public.host_applications a where a.user_id=uid and a.application_status='approved') into host_ok;
  select exists(select 1 from public.host_verification_submissions h
    where h.user_id=uid and h.verification_status='approved'
      and h.date_of_birth<=(current_date-interval '18 years')::date) into adult_verified;
  select exists(select 1 from public.agencies a where a.owner_id=uid and a.agency_status='approved'
    and a.agency_type in ('streamer','both')) into agency_owner_ok;

  select coalesce(jsonb_agg(jsonb_build_object(
    'currency_code',currency_code,'usd_per_unit',usd_per_unit) order by currency_code),'[]'::jsonb)
  into rates from public.zoonl_payout_currency_rates where enabled=true;
  select coalesce(jsonb_agg(jsonb_build_object(
    'currency_code',currency_code,'balance',balance) order by currency_code),'[]'::jsonb)
  into wallets_json from public.zoonl_currency_wallets where user_id=uid;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',id,'diamonds_spent',diamonds_spent,'usd_equivalent',usd_equivalent,
    'currency_code',currency_code,'currency_amount',currency_amount,'created_at',created_at)
    order by created_at desc),'[]'::jsonb)
  into conversions from (select * from public.zoonl_cashout_conversions
    where user_id=uid order by created_at desc limit 20) c;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',id,'amount',amount,'fee_percent',fee_percent,'fee_amount',fee_amount,
    'net_amount',net_amount,'currency',currency,'payout_method',payout_method,
    'request_status',request_status,'admin_note',admin_note,'provider_reference',provider_reference,
    'created_at',created_at,'paid_at',paid_at,'processing_due_at',processing_due_at)
    order by created_at desc),'[]'::jsonb)
  into withdrawals from (select * from public.withdrawal_requests
    where user_id=uid order by created_at desc limit 20) wr;
  select coalesce(jsonb_agg(jsonb_build_object(
    'currency_code',ct.currency_code,'transaction_type',ct.transaction_type,
    'amount',ct.amount,'balance_after',ct.balance_after,'description',ct.description,
    'created_at',ct.created_at) order by ct.created_at desc),'[]'::jsonb)
  into currency_transactions
  from (select * from public.zoonl_currency_wallet_transactions
    where user_id=uid order by created_at desc limit 50) ct;
  select jsonb_build_object('agency_id',a.id,'agency_name',a.agency_name,
    'agency_code',a.agency_code,'commission_percent',a.commission_percent)
  into agency
  from public.agencies a
  left join public.agency_members am on am.agency_id=a.id
    and am.user_id=uid and am.member_status='active'
  where a.agency_status='approved' and (a.owner_id=uid or am.user_id=uid)
  order by case when a.owner_id=uid then 0 else 1 end,
    coalesce(am.joined_at,a.created_at) desc limit 1;

  return jsonb_build_object(
    'has_password',has_password,'password_reset_requested_at',reset_at,
    'adult_host_approved',host_ok,
    'cashout_eligible',adult_verified and (host_ok or agency_owner_ok),
    'host_conversion_allowed',adult_verified and host_ok,
    'agency_owner_cashout_allowed',adult_verified and agency_owner_ok,
    'diamonds_balance',w,'cashout_minimum_usd',dash->'cashout_minimum_usd',
    'minimum_cashout_diamonds',dash->'minimum_cashout_diamonds',
    'diamonds_per_usd',dash->'diamonds_per_usd',
    'rules_enforced',dash->'rules_enforced','valid_days',dash->'valid_days',
    'valid_days_required',dash->'valid_days_required',
    'grace_period_active',dash->'grace_period_active',
    'currency_rates',rates,'currency_wallets',wallets_json,
    'conversions',conversions,'withdrawal_history',withdrawals,
    'currency_transactions',currency_transactions,'agency',agency
  );
end;
$function$
;
