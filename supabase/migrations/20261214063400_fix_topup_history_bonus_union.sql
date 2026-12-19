do $topup_union_patch$
declare d text;
begin
  select pg_get_functiondef('public.get_my_topup_history()'::regprocedure) into d;
  d:=replace(d,
    '      t.coins,' || chr(10) || '      t.amount_usd,',
    '      t.coins,' || chr(10) ||
    '      t.coins AS base_coins,' || chr(10) ||
    '      0::numeric AS bonus_percent,' || chr(10) ||
    '      0::bigint AS bonus_coins,' || chr(10) ||
    '      t.amount_usd,'
  );
  d:=replace(d,
    '      NULL::text AS payment_reference,' || chr(10) ||
    '      coalesce(t.receiver_zoonl_id_snapshot, upp.zoonl_id) AS recipient_zoonl_id,',
    '      NULL::text AS payment_reference,' || chr(10) ||
    '      NULL::text AS receipt_path,' || chr(10) ||
    '      coalesce(t.receiver_zoonl_id_snapshot, upp.zoonl_id) AS recipient_zoonl_id,'
  );
  if position('0::numeric AS bonus_percent' in d)=0 or position('NULL::text AS receipt_path' in d)=0 then
    raise exception 'TOPUP_HISTORY_UNION_PATCH_FAILED';
  end if;
  execute d;
end;
$topup_union_patch$;
