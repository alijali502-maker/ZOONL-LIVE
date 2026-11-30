create or replace function public.submit_manual_topup_request(
  p_payment_channel_id uuid,
  p_amount_usd numeric,
  p_payment_reference text,
  p_receipt_path text
) returns jsonb
language plpgsql
security definer
set search_path = 'pg_catalog', 'public', 'auth', 'storage'
as $function$
declare
  v_uid uuid := auth.uid();
  v_coins bigint;
  v_channel public.manual_topup_payment_channels%rowtype;
  v_request_id uuid;
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if p_amount_usd not in (10,20,30,40,50,60) then
    raise exception 'INVALID_TOPUP_PACKAGE';
  end if;
  if length(trim(coalesce(p_payment_reference,''))) < 3 then
    raise exception 'PAYMENT_REFERENCE_REQUIRED';
  end if;
  if coalesce(p_receipt_path,'') not like v_uid::text || '/%' then
    raise exception 'INVALID_RECEIPT_PATH';
  end if;
  select * into v_channel
    from public.manual_topup_payment_channels
   where id = p_payment_channel_id and is_active = true
   for share;
  if not found then raise exception 'PAYMENT_CHANNEL_UNAVAILABLE'; end if;
  if not exists (
    select 1 from storage.objects
     where bucket_id = 'topup-receipts-private' and name = p_receipt_path
  ) then raise exception 'RECEIPT_NOT_FOUND'; end if;

  -- Official ZOONL rate: USD 1 = 10,000 coins.
  v_coins := (p_amount_usd * 10000)::bigint;
  insert into public.manual_topup_requests(
    user_id,payment_channel_id,amount_usd,coins,payment_reference,receipt_path
  ) values (
    v_uid,p_payment_channel_id,p_amount_usd,v_coins,trim(p_payment_reference),p_receipt_path
  ) returning id into v_request_id;

  return jsonb_build_object(
    'success',true,'request_id',v_request_id,
    'amount_usd',p_amount_usd,'coins',v_coins,'status','pending'
  );
end;
$function$;