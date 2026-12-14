create or replace function public.owner_list_direct_topup_history(p_limit integer default 200)
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_rows jsonb;
begin
  if auth.uid() is null or not public.is_zoonl_owner() then
    raise exception 'OWNER_ONLY';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', wt.id,
    'user_id', wt.user_id,
    'display_name', coalesce(p.display_name, upp.display_name, upp.username, 'ZOONL User'),
    'zoonl_id', upp.zoonl_id,
    'transaction_type', wt.transaction_type,
    'amount', wt.amount,
    'currency', wt.currency,
    'description', wt.description,
    'created_at', wt.created_at
  ) order by wt.created_at desc), '[]'::jsonb)
  into v_rows
  from (
    select * from public.wallet_transactions
    where transaction_type in ('owner_topup','admin_topup')
    order by created_at desc
    limit greatest(1, least(coalesce(p_limit,200),1000))
  ) wt
  left join public.profiles p on p.id = wt.user_id
  left join public.user_public_profiles upp on upp.user_id = wt.user_id;
  return v_rows;
end;
$$;
revoke all on function public.owner_list_direct_topup_history(integer) from public, anon;
grant execute on function public.owner_list_direct_topup_history(integer) to authenticated;
