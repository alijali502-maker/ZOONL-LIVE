
do $$ declare v_coins numeric; v_diamonds numeric;
begin
  select coins_per_usd,diamonds_per_usd into v_coins,v_diamonds
  from public.zoonl_earning_settings where id=1;
  if coalesce(v_coins,0)<=0 or coalesce(v_diamonds,0)<=0 then
    raise exception 'ZOONL_CURRENCY_RATES_INVALID';
  end if;
end $$;

create temporary table _zoonl_currency_wallet_opening on commit drop as
select w.user_id,w.currency_code,w.balance-coalesce(sum(t.amount),0) opening_balance
from public.zoonl_currency_wallets w
left join public.zoonl_currency_wallet_transactions t
  on t.user_id=w.user_id and t.currency_code=w.currency_code
group by w.user_id,w.currency_code,w.balance;

create temporary table _zoonl_gift_earning_revalue on commit drop as
with rates as (select coins_per_usd,diamonds_per_usd from public.zoonl_earning_settings where id=1)
select l.id ledger_id,l.user_id,
  l.gross_diamonds old_gross_coins,
  l.agency_commission_diamonds old_commission_coins,
  l.streamer_diamonds old_host_coins,
  l.platform_retained_diamonds old_platform_coins,
  round(l.gross_diamonds::numeric/r.coins_per_usd*r.diamonds_per_usd)::bigint new_gross_diamonds,
  round(l.agency_commission_diamonds::numeric/r.coins_per_usd*r.diamonds_per_usd)::bigint new_commission_diamonds,
  least(
    round(l.streamer_diamonds::numeric/r.coins_per_usd*r.diamonds_per_usd)::bigint,
    greatest(0,
      round(l.gross_diamonds::numeric/r.coins_per_usd*r.diamonds_per_usd)::bigint
      - round(l.agency_commission_diamonds::numeric/r.coins_per_usd*r.diamonds_per_usd)::bigint)
  ) new_host_diamonds,
  round(l.agency_commission_diamonds::numeric/r.coins_per_usd,2) new_commission_usd,
  round(l.gross_diamonds::numeric/r.coins_per_usd,2) new_gross_usd,
  round(l.streamer_diamonds::numeric/r.coins_per_usd,2) new_host_usd,
  r.coins_per_usd,r.diamonds_per_usd
from public.zoonl_earning_ledger l cross join rates r
where l.event_type in ('gift_earning','gift_earning_legacy');

create temporary table _zoonl_cashout_revalue on commit drop as
with rates as (select coins_per_usd,diamonds_per_usd from public.zoonl_earning_settings where id=1)
select c.id conversion_id,c.earning_ledger_id,c.user_id,c.currency_code,
  c.diamonds_spent old_coin_debit,c.usd_equivalent old_usd,
  c.currency_amount old_currency_amount,c.usd_per_unit old_usd_per_unit,
  round(c.diamonds_spent::numeric/r.coins_per_usd*r.diamonds_per_usd)::bigint new_diamond_debit,
  round(c.diamonds_spent::numeric/r.coins_per_usd,2) new_usd,
  case when c.currency_code='AED' and c.usd_per_unit>1
    then round(1/c.usd_per_unit,8) else c.usd_per_unit end new_usd_per_unit,
  r.coins_per_usd,r.diamonds_per_usd
from public.zoonl_cashout_conversions c cross join rates r;

create temporary table _zoonl_agency_commission_revalue on commit drop as
select c.ledger_id,c.owner_id,c.usd_amount old_usd,
  g.new_commission_diamonds,g.new_commission_usd,
  g.old_commission_coins,g.coins_per_usd,g.diamonds_per_usd
from public.zoonl_agency_commission_wallet_credits c
join _zoonl_gift_earning_revalue g on g.ledger_id=c.ledger_id;

create temporary table _zoonl_diamond_wallet_delta on commit drop as
select user_id,sum(delta)::bigint delta
from (
  select user_id,sum(new_host_diamonds-old_host_coins)::numeric delta
  from _zoonl_gift_earning_revalue group by user_id
  union all
  select user_id,sum(old_coin_debit-new_diamond_debit)::numeric delta
  from _zoonl_cashout_revalue group by user_id
) x group by user_id;

do $$
begin
  if exists (
    select 1 from _zoonl_diamond_wallet_delta d
    left join public.wallets w on w.user_id=d.user_id
    where w.user_id is null or coalesce(w.diamonds,0)+d.delta<0
  ) then raise exception 'ZOONL_DIAMOND_REVALUATION_WOULD_CREATE_INVALID_BALANCE'; end if;
end $$;

update public.zoonl_earning_ledger l
set gross_diamonds=g.new_gross_diamonds,
    agency_commission_diamonds=g.new_commission_diamonds,
    streamer_diamonds=g.new_host_diamonds,
    platform_retained_diamonds=greatest(0,g.new_gross_diamonds-g.new_commission_diamonds-g.new_host_diamonds),
    metadata=coalesce(l.metadata,'{}'::jsonb)||jsonb_build_object(
      'creator_remuneration_coins_original',g.old_gross_coins,
      'agency_commission_coins_original',g.old_commission_coins,
      'streamer_coins_original',g.old_host_coins,
      'platform_retained_coins_original',g.old_platform_coins,
      'coins_per_usd_snapshot',g.coins_per_usd,
      'diamonds_per_usd_snapshot',g.diamonds_per_usd,
      'gross_usd',g.new_gross_usd,
      'agency_commission_usd',g.new_commission_usd,
      'streamer_usd',g.new_host_usd,
      'agency_commission_percent_applied',
        case when g.old_gross_coins>0 then round(g.old_commission_coins::numeric/g.old_gross_coins*100,4) else 0 end,
      'currency_units_corrected',true
    )
from _zoonl_gift_earning_revalue g where l.id=g.ledger_id;

update public.wallet_transactions wt
set amount=g.new_host_diamonds,
    description=coalesce(wt.description,'ZOONL LIVE gift earning')||
      ' • revalued from creator Coins using configured currency rates'
from _zoonl_gift_earning_revalue g
where wt.reference_id=g.ledger_id and wt.currency='diamonds' and wt.transaction_type='gift_earning';

update public.streamer_earnings se
set gross_amount=g.new_gross_diamonds,
    agency_commission=g.new_commission_diamonds,
    streamer_amount=g.new_host_diamonds,
    currency='DIAMOND'
from _zoonl_gift_earning_revalue g where se.reference_id=g.ledger_id;

delete from public.zoonl_currency_wallet_transactions t
using _zoonl_agency_commission_revalue g
where t.reference_id=g.ledger_id and t.currency_code='USD'
  and t.transaction_type='agency_commission_credit'
  and (g.new_commission_diamonds<=0 or g.new_commission_usd<=0);

delete from public.zoonl_agency_commission_wallet_credits c
using _zoonl_agency_commission_revalue g
where c.ledger_id=g.ledger_id
  and (g.new_commission_diamonds<=0 or g.new_commission_usd<=0);

update public.zoonl_agency_commission_wallet_credits c
set commission_diamonds=g.new_commission_diamonds,
    diamonds_per_usd=g.diamonds_per_usd,
    usd_amount=g.new_commission_usd
from _zoonl_agency_commission_revalue g
where c.ledger_id=g.ledger_id
  and g.new_commission_diamonds>0 and g.new_commission_usd>0;

update public.zoonl_currency_wallet_transactions t
set amount=g.new_commission_usd,
    description='ZOONL LIVE Host Agency commission • '||g.old_commission_coins::text||
      ' Coins at '||g.coins_per_usd::text||' Coins per USD'
from _zoonl_agency_commission_revalue g
where t.reference_id=g.ledger_id and t.currency_code='USD'
  and t.transaction_type='agency_commission_credit'
  and g.new_commission_diamonds>0 and g.new_commission_usd>0;

update public.zoonl_cashout_conversions c
set diamonds_spent=r.new_diamond_debit,
    usd_equivalent=r.new_usd,
    currency_amount=round(r.new_usd/r.new_usd_per_unit,2),
    usd_per_unit=r.new_usd_per_unit
from _zoonl_cashout_revalue r where c.id=r.conversion_id;

update public.zoonl_earning_ledger l
set gross_diamonds=r.new_diamond_debit,
    metadata=coalesce(l.metadata,'{}'::jsonb)||jsonb_build_object(
      'source_debit_coins_original',r.old_coin_debit,
      'usd_equivalent',r.new_usd,
      'currency_amount',round(r.new_usd/r.new_usd_per_unit,2),
      'usd_per_unit',r.new_usd_per_unit,
      'coins_per_usd_snapshot',r.coins_per_usd,
      'diamonds_per_usd_snapshot',r.diamonds_per_usd,
      'currency_units_corrected',true
    )
from _zoonl_cashout_revalue r
where l.id=r.earning_ledger_id and l.event_type='cashout_debit';

update public.wallet_transactions wt
set amount=-r.new_diamond_debit,
    description='Diamonds converted to payout wallet • corrected Coins-to-USD conversion'
from _zoonl_cashout_revalue r
where wt.reference_id=r.earning_ledger_id
  and wt.transaction_type='cashout_conversion' and wt.currency='diamonds';

update public.zoonl_currency_wallet_transactions t
set amount=round(r.new_usd/r.new_usd_per_unit,2),
    description='Corrected payout conversion from creator Coins to USD, then payout currency'
from _zoonl_cashout_revalue r
where t.reference_id=r.conversion_id
  and t.transaction_type='cashout_conversion_credit'
  and t.currency_code=r.currency_code;

update public.zoonl_payout_currency_rates p
set usd_per_unit=r.new_usd_per_unit
from (select distinct currency_code,new_usd_per_unit from _zoonl_cashout_revalue where currency_code='AED') r
where p.currency_code=r.currency_code and p.usd_per_unit>1;

update public.wallets w
set diamonds=w.diamonds+d.delta,updated_at=now()
from _zoonl_diamond_wallet_delta d where w.user_id=d.user_id;

with recalculated as (
  select o.user_id,o.currency_code,o.opening_balance+coalesce(sum(t.amount),0) new_balance
  from _zoonl_currency_wallet_opening o
  left join public.zoonl_currency_wallet_transactions t
    on t.user_id=o.user_id and t.currency_code=o.currency_code
  group by o.user_id,o.currency_code,o.opening_balance
)
update public.zoonl_currency_wallets w
set balance=r.new_balance,updated_at=now()
from recalculated r where w.user_id=r.user_id and w.currency_code=r.currency_code;

with running as (
  select t.id,o.opening_balance+sum(t.amount) over(
    partition by t.user_id,t.currency_code order by t.created_at,t.id
    rows between unbounded preceding and current row
  ) balance_after
  from public.zoonl_currency_wallet_transactions t
  join _zoonl_currency_wallet_opening o
    on o.user_id=t.user_id and o.currency_code=t.currency_code
)
update public.zoonl_currency_wallet_transactions t
set balance_after=r.balance_after from running r where t.id=r.id;

create or replace function public.apply_zoonl_earning_ledger()
returns trigger language plpgsql security definer
set search_path to 'pg_catalog','public','auth'
as $function$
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

  select ag.id,greatest(0,least(100,coalesce(ag.commission_percent,0)))
    into a_id,commission_pct
  from public.agency_members am
  join public.agencies ag on ag.id=am.agency_id
  where am.user_id=new.receiver_id and am.member_status='active'
    and am.joined_at<=new.created_at and ag.agency_status='approved'
  order by am.joined_at desc limit 1;

  if a_id is not null then
    commission_coins:=round(gross_coins*commission_pct/100.0)::bigint;
    host_coins:=greatest(0,gross_coins-commission_coins);
    platform_coins:=0;
  else
    host_coins:=round(gross_coins*coalesce(s.direct_host_share_percent,70)/100.0)::bigint;
    commission_coins:=0;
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
        ' creator Coins • Host net '||host_usd::text||' USD',new.created_at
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
$function$;

create or replace function public.credit_zoonl_agency_commission_to_wallet(p_ledger_id uuid)
returns void language plpgsql security definer
set search_path to 'pg_catalog','public','auth'
as $function$
declare
  v_ledger public.zoonl_earning_ledger%rowtype;
  v_owner_id uuid;
  v_rate numeric(18,4);
  v_usd numeric(18,2);
  v_inserted uuid;
  v_balance numeric(18,2);
  v_coins numeric(20,2);
  v_coins_per_usd numeric(18,4);
begin
  select * into v_ledger from public.zoonl_earning_ledger where id=p_ledger_id;
  if not found or v_ledger.agency_id is null
     or coalesce(v_ledger.agency_commission_diamonds,0)<=0 then return; end if;

  select owner_id into v_owner_id from public.agencies
  where id=v_ledger.agency_id and agency_status='approved'
    and agency_type in ('streamer','both');
  if v_owner_id is null then return; end if;

  select diamonds_per_usd,coins_per_usd into v_rate,v_coins_per_usd
  from public.zoonl_earning_settings where id=1;
  if v_rate is null or v_rate<=0 then raise exception 'DIAMOND_USD_RATE_UNAVAILABLE'; end if;

  if v_ledger.metadata ? 'agency_commission_usd' then
    v_usd:=round((v_ledger.metadata->>'agency_commission_usd')::numeric,2);
    v_coins:=coalesce((v_ledger.metadata->>'agency_commission_coins')::numeric,0);
    v_coins_per_usd:=coalesce((v_ledger.metadata->>'coins_per_usd')::numeric,v_coins_per_usd);
  else
    v_usd:=round(v_ledger.agency_commission_diamonds/v_rate,2);
    v_coins:=null;
  end if;
  if v_usd<=0 then return; end if;

  insert into public.zoonl_agency_commission_wallet_credits(
    ledger_id,agency_id,owner_id,commission_diamonds,diamonds_per_usd,usd_amount
  ) values(
    p_ledger_id,v_ledger.agency_id,v_owner_id,
    v_ledger.agency_commission_diamonds,v_rate,v_usd
  ) on conflict(ledger_id) do nothing returning ledger_id into v_inserted;
  if v_inserted is null then return; end if;

  insert into public.zoonl_currency_wallets(user_id,currency_code,balance)
  values(v_owner_id,'USD',v_usd)
  on conflict(user_id,currency_code) do update
    set balance=public.zoonl_currency_wallets.balance+excluded.balance,updated_at=now();

  select balance into v_balance from public.zoonl_currency_wallets
  where user_id=v_owner_id and currency_code='USD';

  insert into public.zoonl_currency_wallet_transactions(
    user_id,currency_code,transaction_type,amount,balance_after,reference_id,description
  ) values(
    v_owner_id,'USD','agency_commission_credit',v_usd,v_balance,p_ledger_id,
    'ZOONL LIVE Host Agency commission • '||
      coalesce(v_coins::text||' Coins at '||v_coins_per_usd::text||' Coins/USD',
        v_ledger.agency_commission_diamonds::text||' Diamond-equivalent units')
  );
end;
$function$;
