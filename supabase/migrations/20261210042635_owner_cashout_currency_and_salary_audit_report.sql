CREATE OR REPLACE FUNCTION public.get_owner_cashout_audit_report(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'auth'
AS $function$
declare lim integer:=greatest(1,least(coalesce(p_limit,50),200));
 conv jsonb;
 tx jsonb;
 salary jsonb;
begin
 if auth.uid() is null then raise exception 'LOGIN_REQUIRED'; end if;
 if not public.is_zoonl_owner() then raise exception 'OWNER_ONLY'; end if;

 select coalesce(jsonb_agg(jsonb_build_object(
   'id',x.id,'user_id',x.user_id,'display_name',coalesce(p.display_name,p.username,'ZOONL User'),
   'zoonl_id',upp.zoonl_id,'agency_name',coalesce(a.agency_name,'Main Branch'),
   'diamonds_spent',x.diamonds_spent,'usd_equivalent',x.usd_equivalent,
   'currency_code',x.currency_code,'currency_amount',x.currency_amount,
   'usd_per_unit',x.usd_per_unit,'created_at',x.created_at
 ) order by x.created_at desc),'[]'::jsonb)
 into conv
 from (
   select * from public.zoonl_cashout_conversions order by created_at desc limit lim
 ) x
 left join public.profiles p on p.id=x.user_id
 left join public.user_public_profiles upp on upp.user_id=x.user_id
 left join public.agencies a on a.id=x.agency_id;

 select coalesce(jsonb_agg(jsonb_build_object(
   'id',x.id,'user_id',x.user_id,'display_name',coalesce(p.display_name,p.username,'ZOONL User'),
   'zoonl_id',upp.zoonl_id,'currency_code',x.currency_code,
   'transaction_type',x.transaction_type,'amount',x.amount,
   'balance_after',x.balance_after,'reference_id',x.reference_id,
   'description',x.description,'created_at',x.created_at
 ) order by x.created_at desc),'[]'::jsonb)
 into tx
 from (
   select * from public.zoonl_currency_wallet_transactions order by created_at desc limit lim
 ) x
 left join public.profiles p on p.id=x.user_id
 left join public.user_public_profiles upp on upp.user_id=x.user_id;

 select coalesce(jsonb_agg(jsonb_build_object(
   'id',x.id,'user_id',x.user_id,'display_name',coalesce(p.display_name,p.username,'ZOONL User'),
   'zoonl_id',upp.zoonl_id,'month_start',x.month_start,'salary_amount',x.salary_amount,
   'salary_currency',x.salary_currency,'actual_earning_diamonds',x.actual_earning_diamonds,
   'valid_days',x.valid_days,'live_minutes',x.live_minutes,'status',x.status,'paid_at',x.paid_at
 ) order by x.paid_at desc),'[]'::jsonb)
 into salary
 from (
   select * from public.zoonl_basic_salary_settlements order by paid_at desc limit lim
 ) x
 left join public.profiles p on p.id=x.user_id
 left join public.user_public_profiles upp on upp.user_id=x.user_id;

 return jsonb_build_object('conversions',conv,'currency_transactions',tx,'salary_settlements',salary);
end;
$function$
;
revoke all on function public.get_owner_cashout_audit_report(integer) from public,anon,authenticated;
grant execute on function public.get_owner_cashout_audit_report(integer) to authenticated;
