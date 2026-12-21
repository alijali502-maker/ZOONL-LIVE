-- Allocate the Creator 50% pool among active approved creators by validated monetized views.
-- The other 50% remains the ZOONL share recorded on the verified Google revenue batch.
-- This function is server-only: a trusted service-role job calls it after revenue verification.

create or replace function public.allocate_creator_google_revenue_batch(p_batch_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_batch public.creator_google_revenue_batches%rowtype;
  v_total_views numeric(24,0);
  v_creator_count integer := 0;
  v_allocated numeric(16,4) := 0;
  v_remaining numeric(16,4);
  v_amount numeric(16,4);
  v_row record;
  v_index integer := 0;
begin
  select * into v_batch
  from public.creator_google_revenue_batches
  where id = p_batch_id
  for update;

  if not found then
    raise exception 'Google revenue batch not found';
  end if;

  if v_batch.status = 'allocated' then
    return jsonb_build_object(
      'status', 'already_allocated',
      'batch_id', p_batch_id,
      'creator_pool_amount', v_batch.creator_pool_amount,
      'zoonl_share_amount', v_batch.zoonl_share_amount
    );
  end if;

  if v_batch.status <> 'verified' then
    raise exception 'Only verified Google revenue batches can be allocated';
  end if;

  select coalesce(sum(m.valid_views_count), 0), count(*)
    into v_total_views, v_creator_count
  from public.creator_monetization_metric_snapshots m
  join public.creator_monetization_accounts a
    on a.creator_user_id = m.creator_user_id
   and a.status = 'active'
  where m.valid_views_count > 0;

  if v_total_views <= 0 or v_creator_count = 0 then
    raise exception 'No active approved creators with validated views are available for allocation';
  end if;

  v_remaining := v_batch.creator_pool_amount;

  for v_row in
    select m.creator_user_id, m.valid_views_count
    from public.creator_monetization_metric_snapshots m
    join public.creator_monetization_accounts a
      on a.creator_user_id = m.creator_user_id
     and a.status = 'active'
    where m.valid_views_count > 0
    order by m.creator_user_id
  loop
    v_index := v_index + 1;

    if v_index = v_creator_count then
      -- Give the final row the exact residual so ledger totals equal the pool.
      v_amount := v_remaining;
    else
      v_amount := round(
        v_batch.creator_pool_amount * v_row.valid_views_count / v_total_views,
        4
      );
      v_remaining := v_remaining - v_amount;
    end if;

    if v_amount > 0 then
      insert into public.creator_earnings_ledger (
        creator_user_id, revenue_batch_id, amount, currency,
        entry_type, status, idempotency_key, description, available_at
      ) values (
        v_row.creator_user_id, v_batch.id, v_amount, v_batch.currency,
        'creator_revenue_share', 'pending',
        'google-admob:' || v_batch.source_reference || ':creator:' || v_row.creator_user_id::text,
        '50% Creator pool allocation weighted by validated monetized views',
        null
      )
      on conflict (idempotency_key) do nothing;

      v_allocated := v_allocated + v_amount;
    end if;
  end loop;

  if round(v_allocated, 4) <> round(v_batch.creator_pool_amount, 4) then
    raise exception 'Creator ledger allocation does not reconcile to the Creator pool';
  end if;

  update public.creator_google_revenue_batches
  set status = 'allocated'
  where id = v_batch.id;

  insert into public.creator_monetization_audit_log (
    action, record_id, details
  ) values (
    'allocate_google_revenue_by_valid_views',
    v_batch.id,
    jsonb_build_object(
      'total_valid_views', v_total_views,
      'creator_count', v_creator_count,
      'creator_pool_amount', v_batch.creator_pool_amount,
      'zoonl_share_amount', v_batch.zoonl_share_amount,
      'allocated_creator_amount', v_allocated,
      'allocation_basis', 'validated monetized views'
    )
  );

  return jsonb_build_object(
    'status', 'allocated',
    'batch_id', v_batch.id,
    'creator_count', v_creator_count,
    'total_valid_views', v_total_views,
    'creator_pool_amount', v_batch.creator_pool_amount,
    'zoonl_share_amount', v_batch.zoonl_share_amount,
    'allocated_creator_amount', v_allocated
  );
end;
$$;

revoke all on function public.allocate_creator_google_revenue_batch(uuid) from public, anon, authenticated;
grant execute on function public.allocate_creator_google_revenue_batch(uuid) to service_role;
