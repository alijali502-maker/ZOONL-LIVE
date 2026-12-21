-- Secure application and Owner workflow RPCs for Creator Monetization Center.
drop policy if exists creator_application_self_insert on public.creator_monetization_applications;
revoke insert on public.creator_monetization_applications from anon, authenticated;

create or replace function public.submit_creator_monetization_application(p_creator_note text default null)
returns uuid
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_user uuid := auth.uid();
  v_settings public.creator_monetization_settings%rowtype;
  v_metrics public.creator_monetization_metric_snapshots%rowtype;
  v_application_id uuid;
begin
  if v_user is null then
    raise exception 'Authentication required';
  end if;

  select * into v_settings from public.creator_monetization_settings where id = 1;
  if not found or not v_settings.applications_enabled then
    raise exception 'Creator monetization applications are currently closed';
  end if;

  select * into v_metrics
    from public.creator_monetization_metric_snapshots
    where creator_user_id = v_user;
  if not found then
    raise exception 'Validated creator metrics are not available yet';
  end if;

  if v_metrics.followers_count < v_settings.minimum_followers
     or v_metrics.valid_views_count < v_settings.minimum_valid_views
     or v_metrics.valid_likes_count < v_settings.minimum_valid_likes then
    raise exception 'Creator monetization eligibility requirements are not met';
  end if;

  if exists (
    select 1 from public.creator_monetization_accounts
    where creator_user_id = v_user and status in ('active','paused')
  ) then
    raise exception 'Creator already has a monetization account';
  end if;

  insert into public.creator_monetization_applications (
    creator_user_id, followers_at_application, valid_views_at_application,
    valid_likes_at_application, creator_note
  ) values (
    v_user, v_metrics.followers_count, v_metrics.valid_views_count,
    v_metrics.valid_likes_count, nullif(trim(coalesce(p_creator_note, '')), '')
  ) returning id into v_application_id;

  return v_application_id;
end;
$$;

create or replace function public.owner_update_creator_monetization_settings(
  p_minimum_followers bigint,
  p_minimum_valid_views bigint,
  p_minimum_valid_likes bigint,
  p_creator_share_percent numeric,
  p_zoonl_share_percent numeric,
  p_minimum_payout numeric default null,
  p_payout_currency text default 'USD',
  p_applications_enabled boolean default true
)
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_actor uuid := auth.uid();
begin
  if v_actor is null or not public.is_zoonl_owner() then
    raise exception 'Owner permission required';
  end if;
  if p_minimum_followers < 0 or p_minimum_valid_views < 0 or p_minimum_valid_likes < 0 then
    raise exception 'Eligibility thresholds cannot be negative';
  end if;
  if p_creator_share_percent < 0 or p_zoonl_share_percent < 0
     or round(p_creator_share_percent + p_zoonl_share_percent, 2) <> 100 then
    raise exception 'Creator and ZOONL shares must total exactly 100 percent';
  end if;
  if p_minimum_payout is not null and p_minimum_payout <= 0 then
    raise exception 'Minimum payout must be positive or null';
  end if;
  if nullif(trim(coalesce(p_payout_currency, '')), '') is null then
    raise exception 'Payout currency is required';
  end if;

  update public.creator_monetization_settings
  set minimum_followers = p_minimum_followers,
      minimum_valid_views = p_minimum_valid_views,
      minimum_valid_likes = p_minimum_valid_likes,
      creator_share_percent = p_creator_share_percent,
      zoonl_share_percent = p_zoonl_share_percent,
      minimum_payout = p_minimum_payout,
      payout_currency = upper(trim(p_payout_currency)),
      applications_enabled = p_applications_enabled,
      updated_by = v_actor,
      updated_at = now()
  where id = 1;

  insert into public.creator_monetization_audit_log (
    actor_user_id, action, details
  ) values (
    v_actor, 'update_monetization_settings',
    jsonb_build_object(
      'minimum_followers', p_minimum_followers,
      'minimum_valid_views', p_minimum_valid_views,
      'minimum_valid_likes', p_minimum_valid_likes,
      'creator_share_percent', p_creator_share_percent,
      'zoonl_share_percent', p_zoonl_share_percent,
      'minimum_payout', p_minimum_payout,
      'payout_currency', upper(trim(p_payout_currency)),
      'applications_enabled', p_applications_enabled
    )
  );
end;
$$;

create or replace function public.owner_review_creator_monetization_application(
  p_application_id uuid,
  p_decision text,
  p_review_note text default null
)
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_actor uuid := auth.uid();
  v_creator uuid;
begin
  if v_actor is null or not public.is_zoonl_owner() then
    raise exception 'Owner permission required';
  end if;
  if p_decision not in ('approved','rejected','paused','disabled') then
    raise exception 'Unsupported application decision';
  end if;

  select creator_user_id into v_creator
  from public.creator_monetization_applications
  where id = p_application_id
  for update;

  if v_creator is null then
    raise exception 'Application not found';
  end if;

  update public.creator_monetization_applications
  set status = p_decision,
      review_note = nullif(trim(coalesce(p_review_note, '')), ''),
      reviewed_by = v_actor,
      reviewed_at = now(),
      updated_at = now()
  where id = p_application_id;

  if p_decision = 'approved' then
    insert into public.creator_monetization_accounts (
      creator_user_id, status, approved_application_id, approved_by, approved_at, updated_at
    ) values (v_creator, 'active', p_application_id, v_actor, now(), now())
    on conflict (creator_user_id) do update
      set status = 'active',
          approved_application_id = excluded.approved_application_id,
          approved_by = excluded.approved_by,
          approved_at = excluded.approved_at,
          updated_at = now();
  elsif p_decision in ('paused','disabled') then
    insert into public.creator_monetization_accounts (
      creator_user_id, status, approved_application_id, approved_by, approved_at, updated_at
    ) values (
      v_creator, p_decision, p_application_id, v_actor, now(), now()
    )
    on conflict (creator_user_id) do update
      set status = excluded.status, updated_at = now();
  end if;

  insert into public.creator_monetization_audit_log (
    actor_user_id, action, target_user_id, record_id, details
  ) values (
    v_actor, 'review_creator_application', v_creator, p_application_id,
    jsonb_build_object('decision', p_decision, 'review_note', p_review_note)
  );
end;
$$;

revoke all on function public.submit_creator_monetization_application(text) from public, anon;
grant execute on function public.submit_creator_monetization_application(text) to authenticated;
revoke all on function public.owner_update_creator_monetization_settings(bigint,bigint,bigint,numeric,numeric,numeric,text,boolean) from public, anon;
grant execute on function public.owner_update_creator_monetization_settings(bigint,bigint,bigint,numeric,numeric,numeric,text,boolean) to authenticated;
revoke all on function public.owner_review_creator_monetization_application(uuid,text,text) from public, anon;
grant execute on function public.owner_review_creator_monetization_application(uuid,text,text) to authenticated;
