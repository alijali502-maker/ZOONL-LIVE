alter table public.manual_topup_payment_channels
  add column if not exists bank_name text,
  add column if not exists iban text,
  add column if not exists wallet_name text,
  add column if not exists wallet_number text,
  add column if not exists provider_logo_url text;

create index if not exists manual_topup_channels_country_method_active_idx
  on public.manual_topup_payment_channels (country, payment_method, is_active);

create or replace function public.owner_upsert_manual_topup_card(
  p_id uuid,
  p_label text,
  p_country text,
  p_payment_method text,
  p_account_name text,
  p_account_number text,
  p_bank_name text,
  p_iban text,
  p_wallet_name text,
  p_wallet_number text,
  p_provider_logo_url text,
  p_instructions text,
  p_is_active boolean
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $function$
declare
  v_uid uuid := auth.uid();
  v_dob date;
  v_id uuid;
  v_method text := upper(trim(coalesce(p_payment_method, '')));
begin
  if v_uid is null or not public.is_zoonl_owner() then
    raise exception 'OWNER_ONLY';
  end if;

  select date_of_birth into v_dob
  from public.profiles
  where id = v_uid;

  if v_dob is null or date_part('year', age(current_date, v_dob)) < 18 then
    raise exception 'ADULT_OWNER_VERIFICATION_REQUIRED';
  end if;

  if length(trim(coalesce(p_country, ''))) < 2
     or length(trim(coalesce(p_account_name, ''))) < 2
     or v_method not in ('BANK_TRANSFER', 'WALLET') then
    raise exception 'PAYMENT_CARD_REQUIRED_FIELDS';
  end if;

  if v_method = 'BANK_TRANSFER' then
    if length(trim(coalesce(p_bank_name, ''))) < 2
       or length(trim(coalesce(p_iban, ''))) < 8
       or length(trim(coalesce(p_account_number, ''))) < 3 then
      raise exception 'BANK_CARD_DETAILS_REQUIRED';
    end if;
  else
    if length(trim(coalesce(p_wallet_name, ''))) < 2
       or length(trim(coalesce(p_wallet_number, ''))) < 5 then
      raise exception 'WALLET_CARD_DETAILS_REQUIRED';
    end if;
  end if;

  if p_id is null then
    insert into public.manual_topup_payment_channels(
      label, country, payment_method, account_name, account_number,
      bank_name, iban, wallet_name, wallet_number, provider_logo_url,
      instructions, is_active, created_by, agency_id, agency_name,
      agency_code, agency_zoonl_id
    ) values (
      trim(p_label), trim(p_country), v_method, trim(p_account_name),
      case when v_method = 'WALLET' then trim(p_wallet_number) else trim(p_account_number) end,
      nullif(trim(coalesce(p_bank_name, '')), ''),
      nullif(trim(coalesce(p_iban, '')), ''),
      nullif(trim(coalesce(p_wallet_name, '')), ''),
      nullif(trim(coalesce(p_wallet_number, '')), ''),
      nullif(trim(coalesce(p_provider_logo_url, '')), ''),
      nullif(trim(coalesce(p_instructions, '')), ''),
      coalesce(p_is_active, false), v_uid, null, null, null, null
    ) returning id into v_id;
  else
    update public.manual_topup_payment_channels
    set label = trim(p_label),
        country = trim(p_country),
        payment_method = v_method,
        account_name = trim(p_account_name),
        account_number = case when v_method = 'WALLET' then trim(p_wallet_number) else trim(p_account_number) end,
        bank_name = nullif(trim(coalesce(p_bank_name, '')), ''),
        iban = nullif(trim(coalesce(p_iban, '')), ''),
        wallet_name = nullif(trim(coalesce(p_wallet_name, '')), ''),
        wallet_number = nullif(trim(coalesce(p_wallet_number, '')), ''),
        provider_logo_url = nullif(trim(coalesce(p_provider_logo_url, '')), ''),
        instructions = nullif(trim(coalesce(p_instructions, '')), ''),
        is_active = coalesce(p_is_active, false),
        updated_at = now()
    where id = p_id and agency_id is null
    returning id into v_id;

    if v_id is null then
      raise exception 'PLATFORM_PAYMENT_CARD_NOT_FOUND';
    end if;
  end if;

  return jsonb_build_object('success', true, 'card_id', v_id);
end;
$function$;

revoke all on function public.owner_upsert_manual_topup_card(uuid,text,text,text,text,text,text,text,text,text,text,text,boolean) from public, anon;
grant execute on function public.owner_upsert_manual_topup_card(uuid,text,text,text,text,text,text,text,text,text,text,text,boolean) to authenticated;

create or replace function public.submit_manual_topup_request(
  p_payment_channel_id uuid,
  p_amount_usd numeric,
  p_payment_reference text,
  p_receipt_path text
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth', 'storage'
as $function$
declare
  v_uid uuid := auth.uid();
  v_base bigint;
  v_bonus bigint := 0;
  v_total bigint;
  v_bonus_percent numeric(5,2) := 0;
  v_rate numeric(18,2);
  v_channel public.manual_topup_payment_channels%rowtype;
  v_request_id uuid;
  v_offer public.zoonl_topup_offer_settings%rowtype;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_amount_usd not in (3,5,10,20,50,100,150,180,200,250,300) then
    raise exception 'INVALID_TOPUP_PACKAGE';
  end if;
  if length(trim(coalesce(p_payment_reference, ''))) < 3 then
    raise exception 'PAYMENT_REFERENCE_REQUIRED';
  end if;
  if coalesce(p_receipt_path, '') not like v_uid::text || '/%' then
    raise exception 'INVALID_RECEIPT_PATH';
  end if;

  select coins_per_usd into v_rate
  from public.zoonl_earning_settings where id = 1;
  if v_rate is null or v_rate <= 0 then raise exception 'COIN_RATE_UNAVAILABLE'; end if;

  select * into v_channel from public.manual_topup_payment_channels
  where id = p_payment_channel_id and is_active = true and agency_id is null for share;
  if not found then raise exception 'PAYMENT_CARD_UNAVAILABLE'; end if;

  if not exists (select 1 from storage.objects
    where bucket_id = 'topup-receipts-private' and name = p_receipt_path) then
    raise exception 'RECEIPT_NOT_FOUND';
  end if;

  v_base := round(p_amount_usd * v_rate)::bigint;
  select * into v_offer from public.zoonl_topup_offer_settings where id=true;
  if found and v_offer.is_enabled
     and (v_offer.starts_at is null or v_offer.starts_at <= now())
     and (v_offer.ends_at is null or v_offer.ends_at >= now()) then
    if v_base >= v_offer.tier_3_min_coins then
      v_bonus_percent := v_offer.tier_3_bonus_percent;
    elsif v_base >= v_offer.tier_2_min_coins then
      v_bonus_percent := v_offer.tier_2_bonus_percent;
    elsif v_base >= v_offer.tier_1_min_coins then
      v_bonus_percent := v_offer.tier_1_bonus_percent;
    end if;
  end if;
  v_bonus := round(v_base * v_bonus_percent / 100)::bigint;
  v_total := v_base + v_bonus;

  insert into public.manual_topup_requests(
    user_id,payment_channel_id,amount_usd,coins,payment_reference,receipt_path,
    coins_per_usd,base_coins,bonus_percent,bonus_coins
  ) values (
    v_uid,p_payment_channel_id,p_amount_usd,v_total,trim(p_payment_reference),
    p_receipt_path,v_rate,v_base,v_bonus_percent,v_bonus
  ) returning id into v_request_id;

  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(v_uid,'ZOONL LIVE • OFFICIAL TOP-UP',
    'Your payment proof was received. Status: WAITING FOR VERIFICATION. Coins will be credited after approval.',
    'official_topup_pending',v_request_id,false);

  return jsonb_build_object('success',true,'request_id',v_request_id,
    'amount_usd',p_amount_usd,'base_coins',v_base,'bonus_percent',v_bonus_percent,
    'bonus_coins',v_bonus,'coins',v_total,'coins_per_usd',v_rate,'status','pending');
end;
$function$;

create or replace function public.owner_review_manual_topup_request(
  p_request_id uuid,
  p_decision text,
  p_review_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog', 'public', 'auth'
as $function$
declare
 v_uid uuid:=auth.uid();
 v_request public.manual_topup_requests%rowtype;
 v_channel public.manual_topup_payment_channels%rowtype;
 v_owner boolean;
 v_admin boolean;
 v_max bigint;
 v_daily bigint;
 v_used bigint;
 v_decision text:=lower(trim(coalesce(p_decision,'')));
 v_zoonl_id text;
 v_wallet_tx_id uuid;
 v_transaction_number text;
 v_message text;
 v_membership jsonb;
begin
 if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
 v_owner:=public.is_zoonl_owner();
 v_admin:=public.is_zoonl_admin_allowed('manage_topups');
 if not v_owner and not v_admin then raise exception 'TOPUP_REVIEW_NOT_ALLOWED'; end if;
 if v_decision not in ('approved','rejected') then raise exception 'INVALID_DECISION'; end if;
 select * into v_request from public.manual_topup_requests where id=p_request_id for update;
 if not found then raise exception 'TOPUP_REQUEST_NOT_FOUND'; end if;
 if v_request.request_status<>'pending' then raise exception 'TOPUP_REQUEST_ALREADY_REVIEWED'; end if;
 select * into v_channel from public.manual_topup_payment_channels where id=v_request.payment_channel_id;
 select zoonl_id into v_zoonl_id from public.user_public_profiles where user_id=v_request.user_id;
 v_transaction_number:='TOP-'||upper(substr(p_request_id::text,1,8));

 if v_decision='approved' then
  if not v_owner then
   select max_coins_per_transaction,daily_coin_limit into v_max,v_daily
   from public.owner_admin_permissions where admin_user_id=v_uid and permission_key='manage_topups' and is_allowed=true;
   if v_max is null or v_request.coins>v_max then raise exception 'ADMIN_TRANSACTION_LIMIT_EXCEEDED'; end if;
   insert into public.admin_topup_usage(admin_user_id,usage_date,coins_added)
   values(v_uid,current_date,v_request.coins)
   on conflict(admin_user_id,usage_date) do update
   set coins_added=public.admin_topup_usage.coins_added+excluded.coins_added,updated_at=now()
   where public.admin_topup_usage.coins_added+excluded.coins_added<=v_daily
   returning coins_added into v_used;
   if v_used is null then raise exception 'ADMIN_DAILY_LIMIT_EXCEEDED'; end if;
  end if;

  insert into public.wallets(user_id,coins,diamonds) values(v_request.user_id,v_request.coins,0)
  on conflict(user_id) do update set coins=public.wallets.coins+excluded.coins,updated_at=now();

  insert into public.wallet_transactions(user_id,transaction_type,currency,amount,reference_id,description)
  values(v_request.user_id,'manual_topup','coins',v_request.coins,p_request_id,
   'ZOONL LIVE • OFFICIAL TOP-UP • ZOONL ID '||coalesce(v_zoonl_id,'—')||
   ' • Base '||coalesce(v_request.base_coins,v_request.coins)::text||
   ' • Bonus '||coalesce(v_request.bonus_percent,0)::text||'% (+'||coalesce(v_request.bonus_coins,0)::text||')')
  returning id into v_wallet_tx_id;

  v_membership:=public.zoonl_grant_topup_membership(v_request.user_id,coalesce(v_request.base_coins,v_request.coins));
  v_message:='Your ZOONL LIVE top-up is complete. ZOONL ID '||coalesce(v_zoonl_id,'—')||
   ' • '||coalesce(v_request.base_coins,v_request.coins)::text||' base + '||
   coalesce(v_request.bonus_coins,0)::text||' bonus = '||v_request.coins::text||
   ' Coins • USD '||to_char(v_request.amount_usd,'FM999999990.00')||
   ' • Transaction '||v_transaction_number||' • Status: COMPLETED'||
   case when coalesce((v_membership->>'granted')::boolean,false)
    then ' • '||(v_membership->>'membership')||' membership active for 5 days.' else '' end;

  update public.manual_topup_requests set request_status='approved',reviewed_by=v_uid,reviewed_at=now(),
   review_note=coalesce(nullif(trim(p_review_note),''),review_note) where id=p_request_id;

  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(v_request.user_id,'ZOONL LIVE • OFFICIAL TOP-UP',v_message,'official_topup_completed',p_request_id,false);
 else
  v_message:='Your ZOONL LIVE top-up request was not approved. Transaction '||v_transaction_number||
   ' • Status: NOT APPROVED'||
   case when nullif(trim(p_review_note),'') is null then '' else ' • Note: '||trim(p_review_note) end;
  update public.manual_topup_requests set request_status='rejected',reviewed_by=v_uid,reviewed_at=now(),
   review_note=coalesce(nullif(trim(p_review_note),''),review_note) where id=p_request_id;
  insert into public.user_notifications(user_id,title,body,notification_type,related_id,is_read)
  values(v_request.user_id,'ZOONL LIVE • OFFICIAL TOP-UP',v_message,'official_topup_rejected',p_request_id,false);
 end if;

 return jsonb_build_object('success',true,'request_id',p_request_id,'status',v_decision,
  'coins_credited',case when v_decision='approved' then v_request.coins else 0 end,
  'base_coins',v_request.base_coins,'bonus_percent',v_request.bonus_percent,'bonus_coins',v_request.bonus_coins,
  'amount_usd',v_request.amount_usd,'coins_per_usd',v_request.coins_per_usd,
  'transaction_number',v_transaction_number,'wallet_transaction_id',v_wallet_tx_id,'membership',v_membership);
end;
$function$;

revoke all on function public.submit_manual_topup_request(uuid,numeric,text,text) from public, anon;
grant execute on function public.submit_manual_topup_request(uuid,numeric,text,text) to authenticated;
revoke all on function public.owner_review_manual_topup_request(uuid,text,text) from public, anon;
grant execute on function public.owner_review_manual_topup_request(uuid,text,text) to authenticated;
