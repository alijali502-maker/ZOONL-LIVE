-- Trusted ingestion records Google revenue as pending; Owner verifies actual settlement before allocation.
create or replace function public.record_creator_google_revenue_batch(
  p_source_reference text,
  p_reporting_period_start date,
  p_reporting_period_end date,
  p_currency text,
  p_gross_revenue numeric,
  p_adjustments numeric default 0,
  p_provider_payload_hash text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_settings public.creator_monetization_settings%rowtype;
  v_eligible numeric(16,4);
  v_creator_pool numeric(16,4);
  v_zoonl_share numeric(16,4);
  v_id uuid;
  v_existing public.creator_google_revenue_batches%rowtype;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Service role required';
  end if;
  if nullif(trim(coalesce(p_source_reference, '')), '') is null then
    raise exception 'Google report reference is required';
  end if;
  if p_reporting_period_start is null or p_reporting_period_end is null
     or p_reporting_period_end < p_reporting_period_start then
    raise exception 'Invalid Google reporting period';
  end if;
  if p_gross_revenue is null or p_gross_revenue < 0
     or coalesce(p_adjustments, 0) + p_gross_revenue < 0 then
    raise exception 'Invalid Google revenue amount';
  end if;
  if nullif(trim(coalesce(p_currency, '')), '') is null then
    raise exception 'Currency is required';
  end if;

  select * into v_settings
  from public.creator_monetization_settings
  where id = 1;
  if not found then
    raise exception 'Creator monetization settings are missing';
  end if;

  v_eligible := round(p_gross_revenue + coalesce(p_adjustments, 0), 4);
  v_creator_pool := round(v_eligible * v_settings.creator_share_percent / 100, 4);
  v_zoonl_share := v_eligible - v_creator_pool;

  insert into public.creator_google_revenue_batches (
    source_reference, reporting_period_start, reporting_period_end, currency,
    gross_revenue, adjustments, eligible_net_revenue, creator_pool_amount,
    zoonl_share_amount, status, provider_payload_hash
  ) values (
    trim(p_source_reference), p_reporting_period_start, p_reporting_period_end,
    upper(trim(p_currency)), p_gross_revenue, coalesce(p_adjustments, 0),
    v_eligible, v_creator_pool, v_zoonl_share, 'pending', p_provider_payload_hash
  )
  on conflict (source_reference) do nothing
  returning id into v_id;

  if v_id is null then
    select * into v_existing
    from public.creator_google_revenue_batches
    where source_reference = trim(p_source_reference);
    if not found
       or v_existing.reporting_period_start <> p_reporting_period_start
       or v_existing.reporting_period_end <> p_reporting_period_end
       or v_existing.currency <> upper(trim(p_currency))
       or v_existing.gross_revenue <> p_gross_revenue
       or v_existing.adjustments <> coalesce(p_adjustments, 0)
       or v_existing.provider_payload_hash is distinct from p_provider_payload_hash then
      raise exception 'Google source reference already exists with different report data';
    end if;
    return v_existing.id;
  end if;

  insert into public.creator_monetization_audit_log (
    action, record_id, details
  ) values (
    'record_google_admob_revenue_batch',
    v_id,
    jsonb_build_object(
      'source_reference', trim(p_source_reference),
      'eligible_net_revenue', v_eligible,
      'creator_pool_amount', v_creator_pool,
      'zoonl_share_amount', v_zoonl_share,
      'status', 'pending'
    )
  );

  return v_id;
end;
$$;

revoke all on function public.record_creator_google_revenue_batch(text,date,date,text,numeric,numeric,text) from public, anon, authenticated;
grant execute on function public.record_creator_google_revenue_batch(text,date,date,text,numeric,numeric,text) to service_role;

create or replace function public.owner_verify_creator_google_revenue_batch(
  p_batch_id uuid,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_actor uuid := auth.uid();
  v_batch public.creator_google_revenue_batches%rowtype;
begin
  if v_actor is null or not public.is_zoonl_owner() then
    raise exception 'Owner access required';
  end if;

  select * into v_batch
  from public.creator_google_revenue_batches
  where id = p_batch_id
  for update;

  if not found then
    raise exception 'Google revenue batch not found';
  end if;
  if v_batch.status <> 'pending' then
    raise exception 'Only pending Google revenue batches can be verified';
  end if;
  if round(v_batch.creator_pool_amount + v_batch.zoonl_share_amount, 4)
     <> round(v_batch.eligible_net_revenue, 4) then
    raise exception 'Revenue split does not reconcile to eligible net revenue';
  end if;

  update public.creator_google_revenue_batches
  set status = 'verified',
      verified_at = now(),
      verified_by = v_actor
  where id = p_batch_id;

  insert into public.creator_monetization_audit_log (
    actor_user_id, action, record_id, details
  ) values (
    v_actor, 'verify_google_admob_revenue_batch', p_batch_id,
    jsonb_build_object(
      'source_reference', v_batch.source_reference,
      'eligible_net_revenue', v_batch.eligible_net_revenue,
      'creator_pool_amount', v_batch.creator_pool_amount,
      'zoonl_share_amount', v_batch.zoonl_share_amount,
      'note', nullif(trim(coalesce(p_note, '')), '')
    )
  );

  return jsonb_build_object(
    'status', 'verified',
    'batch_id', p_batch_id,
    'creator_pool_amount', v_batch.creator_pool_amount,
    'zoonl_share_amount', v_batch.zoonl_share_amount
  );
end;
$$;

revoke all on function public.owner_verify_creator_google_revenue_batch(uuid,text) from public, anon;
grant execute on function public.owner_verify_creator_google_revenue_batch(uuid,text) to authenticated, service_role;
