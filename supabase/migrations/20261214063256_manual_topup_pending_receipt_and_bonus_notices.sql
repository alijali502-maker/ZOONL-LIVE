do $patch$
declare d text;
begin
  select pg_get_functiondef('public.get_my_cashout_dashboard()'::regprocedure) into d;
  d:=replace(d,'from public.agency_members am join public.agencies a on a.id=am.agency_id',
    'from public.agencies a left join public.agency_members am on am.agency_id=a.id and am.user_id=uid and am.member_status=''active''');
  d:=replace(d,'where am.user_id=uid and am.member_status=''active'' and a.agency_status=''approved''',
    'where a.agency_status=''approved'' and (a.owner_id=uid or am.user_id=uid)');
  d:=replace(d,'order by am.joined_at desc limit 1;',
    'order by case when a.owner_id=uid then 0 else 1 end, coalesce(am.joined_at,a.created_at) desc limit 1;');
  if position('a.owner_id=uid or am.user_id=uid' in d)=0 then raise exception 'CASHOUT_AGENCY_LOOKUP_PATCH_FAILED'; end if;
  execute d;
end;
$patch$;

do $topup_patch$
declare d text;
begin
  select pg_get_functiondef('public.submit_manual_topup_request(uuid,numeric,text,text)'::regprocedure) into d;
  if position('Manual Top-up Request Received' in d)>0 then return; end if;
  d:=replace(d,'  RETURNING id INTO v_request_id;',
    '  RETURNING id INTO v_request_id;' || chr(10) ||
    '  INSERT INTO public.user_notifications(user_id,title,body,notification_type,related_id,is_read)' || chr(10) ||
    '  VALUES(v_uid,''Manual Top-up Request Received'',' || chr(10) ||
    '    ''Your payment receipt is uploaded. '' || v_coins::text || '' Coins (including any eligible bonus) are pending review. Coins will appear after approval.'',' || chr(10) ||
    '    ''manual_topup_pending'',v_request_id,false);');
  if position('Manual Top-up Request Received' in d)=0 then raise exception 'TOPUP_PENDING_NOTICE_PATCH_FAILED'; end if;
  execute d;
end;
$topup_patch$;

do $history_patch$
declare d text;
begin
  select pg_get_functiondef('public.get_my_topup_history()'::regprocedure) into d;
  if position('r.receipt_path' in d)>0 then return; end if;
  d:=replace(d,'      r.payment_reference,','      r.payment_reference, r.receipt_path,');
  if position('r.receipt_path' in d)=0 then raise exception 'TOPUP_RECEIPT_HISTORY_PATCH_FAILED'; end if;
  execute d;
end;
$history_patch$;

do $review_patch$
declare d text;
begin
  select pg_get_functiondef('public.owner_review_manual_topup_request(uuid,text,text)'::regprocedure) into d;
  if position('base + ' in d)>0 then return; end if;
  d:=replace(d,'v_request.coins::text ||',
    'coalesce(v_request.base_coins,v_request.coins)::text || '' base + '' || coalesce(v_request.bonus_coins,0)::text || '' bonus ('' || coalesce(v_request.bonus_percent,0)::text || ''%) = '' || v_request.coins::text ||');
  if position('base + ' in d)=0 then raise exception 'TOPUP_APPROVAL_BONUS_MESSAGE_PATCH_FAILED'; end if;
  execute d;
end;
$review_patch$;
