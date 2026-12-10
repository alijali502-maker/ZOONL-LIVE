-- ZOONL LIVE: complete host-to-agency application and approval path.
-- Uses existing KYC, agency, membership, notification and audit tables.

create or replace function public.submit_host_application(
  p_registration_source text,
  p_agency_code text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_kyc public.host_verification_submissions%rowtype;
  v_source text := lower(trim(coalesce(p_registration_source, '')));
  v_code text := nullif(upper(trim(coalesce(p_agency_code, ''))), '');
  v_application_id uuid;
  v_agency_id uuid;
  v_agency_name text;
begin
  if v_uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if v_source not in ('direct', 'agency') then raise exception 'INVALID_REGISTRATION_SOURCE'; end if;

  select * into v_kyc
  from public.host_verification_submissions
  where user_id = v_uid
    and verification_status = 'approved'
    and date_of_birth <= (current_date - interval '18 years')::date
  order by reviewed_at desc nulls last, created_at desc
  limit 1;

  if not found then raise exception 'APPROVED_ADULT_KYC_REQUIRED'; end if;

  if v_source = 'agency' then
    if v_code is null then raise exception 'AGENCY_CODE_REQUIRED'; end if;
    select a.id, a.agency_name into v_agency_id, v_agency_name
    from public.agency_registration_codes c
    join public.agencies a on a.id = c.agency_id
    where upper(c.code) = v_code
      and c.is_active = true
      and a.agency_status = 'approved'
    limit 1;
    if v_agency_id is null then raise exception 'INVALID_OR_INACTIVE_AGENCY_CODE'; end if;
  else
    v_code := null;
  end if;

  if exists (
    select 1 from public.host_applications
    where user_id = v_uid
      and application_status in ('pending', 'approved')
  ) then
    raise exception 'HOST_APPLICATION_ALREADY_EXISTS';
  end if;

  insert into public.host_applications (
    user_id, date_of_birth, id_photo_path, face_with_id_photo_path,
    application_status, registration_source, agency_id, agency_code
  ) values (
    v_uid, v_kyc.date_of_birth, v_kyc.id_front_path,
    v_kyc.selfie_with_id_path, 'pending', v_source, v_agency_id, v_code
  )
  returning id into v_application_id;

  return jsonb_build_object(
    'success', true,
    'application_id', v_application_id,
    'application_status', 'pending',
    'registration_source', v_source,
    'agency_id', v_agency_id,
    'agency_name', v_agency_name,
    'agency_code', v_code
  );
end;
$$;

create or replace function public.owner_review_host_application(
  p_application_id uuid,
  p_decision text,
  p_review_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_uid uuid := auth.uid();
  v_decision text := lower(trim(coalesce(p_decision, '')));
  v_app public.host_applications%rowtype;
  v_agency_name text;
begin
  if v_uid is null then raise exception 'LOGIN_REQUIRED'; end if;
  if not (
    public.is_zoonl_owner()
    or public.is_zoonl_admin_allowed('manage_hosts')
    or public.is_zoonl_admin_allowed('review_hosts')
  ) then
    raise exception 'PERMISSION_DENIED';
  end if;
  if v_decision not in ('approved', 'rejected') then
    raise exception 'INVALID_DECISION';
  end if;

  select * into v_app
  from public.host_applications
  where id = p_application_id
  for update;

  if not found then raise exception 'HOST_APPLICATION_NOT_FOUND'; end if;
  if v_app.application_status <> 'pending' then
    raise exception 'HOST_APPLICATION_ALREADY_REVIEWED';
  end if;

  if v_decision = 'approved' then
    if not exists (
      select 1 from public.host_verification_submissions h
      where h.user_id = v_app.user_id
        and h.verification_status = 'approved'
        and h.date_of_birth <= (current_date - interval '18 years')::date
    ) then
      raise exception 'APPROVED_ADULT_KYC_REQUIRED';
    end if;

    if v_app.registration_source = 'agency' then
      if v_app.agency_id is null or not exists (
        select 1 from public.agencies a
        join public.agency_registration_codes c on c.agency_id = a.id
        where a.id = v_app.agency_id
          and a.agency_status = 'approved'
          and c.is_active = true
          and upper(c.code) = upper(v_app.agency_code)
      ) then
        raise exception 'AGENCY_NOT_ACTIVE';
      end if;

      insert into public.agency_members(agency_id, user_id, member_role, member_status)
      values(v_app.agency_id, v_app.user_id, 'streamer', 'active')
      on conflict (agency_id, user_id)
      do update set member_role = 'streamer', member_status = 'active';
      
      select agency_name into v_agency_name
      from public.agencies where id = v_app.agency_id;
    end if;
  end if;

  update public.host_applications
  set application_status = v_decision,
      reviewed_by = v_uid,
      reviewed_at = now(),
      review_note = coalesce(nullif(trim(p_review_note), ''), review_note)
  where id = p_application_id;

  insert into public.user_notifications(
    user_id, title, body, notification_type, related_id, is_read
  ) values (
    v_app.user_id,
    case when v_decision = 'approved' then 'Host Registration Approved'
         else 'Host Registration Update' end,
    coalesce(
      nullif(trim(p_review_note), ''),
      case when v_decision = 'approved'
        then 'Your ZOONL LIVE host registration is approved.'
        else 'Your host registration was not approved. Review the note and contact Support if needed.'
      end
    ),
    'host_application',
    p_application_id,
    false
  );

  insert into public.admin_audit_logs(
    admin_id, action_type, target_table, target_id, action_details
  ) values (
    v_uid,
    'host_application_' || v_decision,
    'host_applications',
    p_application_id,
    jsonb_build_object(
      'user_id', v_app.user_id,
      'registration_source', v_app.registration_source,
      'agency_id', v_app.agency_id,
      'agency_code', v_app.agency_code,
      'review_note', p_review_note
    )
  );

  return jsonb_build_object(
    'success', true,
    'application_id', p_application_id,
    'application_status', v_decision,
    'registration_source', v_app.registration_source,
    'agency_id', v_app.agency_id,
    'agency_name', v_agency_name,
    'agency_code', v_app.agency_code
  );
end;
$$;

drop policy if exists host_application_owner_or_admin_read on public.host_applications;
create policy host_application_owner_or_admin_read
on public.host_applications
for select
to authenticated
using (
  public.is_zoonl_owner()
  or public.is_zoonl_admin_allowed('manage_hosts')
  or public.is_zoonl_admin_allowed('review_hosts')
);

grant execute on function public.submit_host_application(text, text) to authenticated;
grant execute on function public.owner_review_host_application(uuid, text, text) to authenticated;


-- Expose only real ledger totals in the authenticated agency owner's dashboard.
create or replace function public.get_my_agency_dashboard()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;

  return jsonb_build_object(
    'agencies', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', a.id,
        'agency_name', a.agency_name,
        'agency_code', a.agency_code,
        'agency_status', a.agency_status,
        'agency_type', a.agency_type,
        'created_at', a.created_at,
        'agency_zoonl_id', owner_public.zoonl_id,
        'contact_details', a.contact_details,
        'country', a.country,
        'official_topup_number', a.official_topup_number,
        'official_whatsapp_number', a.official_whatsapp_number,
        'member_count', (
          select count(*) from public.agency_members am
          where am.agency_id = a.id and am.member_status = 'active'
        ),
        'earnings_by_currency', coalesce((
          select jsonb_object_agg(currency, jsonb_build_object(
            'gross_earnings', gross_earnings,
            'agency_commission', agency_commission,
            'host_earnings', host_earnings
          ))
          from (
            select se.currency,
              sum(se.gross_amount) as gross_earnings,
              sum(se.agency_commission) as agency_commission,
              sum(se.streamer_amount) as host_earnings
            from public.streamer_earnings se
            where se.agency_id = a.id
            group by se.currency
          ) currency_totals
        ), '{}'::jsonb)
      ) order by a.created_at desc)
      from public.agencies a
      left join public.user_public_profiles owner_public
        on owner_public.user_id = a.owner_id
      where a.owner_id = v_uid and a.agency_status = 'approved'
    ), '[]'::jsonb),
    'members', coalesce((
      select jsonb_agg(jsonb_build_object(
        'agency_id', a.id,
        'agency_name', a.agency_name,
        'user_id', am.user_id,
        'display_name', p.display_name,
        'zoonl_id', upp.zoonl_id,
        'member_role', am.member_role,
        'member_status', am.member_status,
        'joined_at', am.joined_at
      ) order by am.joined_at desc)
      from public.agency_members am
      join public.agencies a
        on a.id = am.agency_id
       and a.owner_id = v_uid
       and a.agency_status = 'approved'
      left join public.profiles p on p.id = am.user_id
      left join public.user_public_profiles upp on upp.user_id = am.user_id
      where am.member_status in ('active', 'pending')
    ), '[]'::jsonb)
  );
end;
$$;

-- Authenticated users can resolve an active official agency code to its public identity.
create or replace function public.lookup_official_agency(p_agency_code text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_code text := upper(trim(coalesce(p_agency_code, '')));
  v_result jsonb;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if v_code = '' then raise exception 'AGENCY_CODE_REQUIRED'; end if;

  select jsonb_build_object(
    'agency_id', a.id,
    'agency_name', a.agency_name,
    'agency_code', a.agency_code,
    'agency_type', a.agency_type,
    'agency_status', a.agency_status
  )
  into v_result
  from public.agency_registration_codes c
  join public.agencies a on a.id = c.agency_id
  where upper(c.code) = v_code
    and c.is_active = true
    and a.agency_status = 'approved'
  limit 1;

  if v_result is null then raise exception 'INVALID_OR_INACTIVE_AGENCY_CODE'; end if;
  return v_result;
end;
$$;

grant execute on function public.lookup_official_agency(text) to authenticated;

-- Restrict security-definer RPC entry points to signed-in users.
create or replace function public.get_owner_agency_directory()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'AUTH_REQUIRED'; end if;
  if not (public.is_zoonl_owner() or public.is_zoonl_admin_allowed('manage_agencies')) then
    raise exception 'PERMISSION_DENIED';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'agency_id', a.id,
      'agency_name', a.agency_name,
      'agency_code', a.agency_code,
      'agency_status', a.agency_status,
      'agency_type', a.agency_type,
      'commission_percent', a.commission_percent,
      'owner_id', a.owner_id,
      'country', a.country,
      'created_at', a.created_at,
      'active_hosts', (
        select count(*) from public.agency_members am
        where am.agency_id = a.id and am.member_status = 'active'
      ),
      'earnings_by_currency', coalesce((
        select jsonb_object_agg(currency, jsonb_build_object(
          'gross_earnings', gross_earnings,
          'agency_commission', agency_commission,
          'host_earnings', host_earnings
        ))
        from (
          select se.currency,
            sum(se.gross_amount) as gross_earnings,
            sum(se.agency_commission) as agency_commission,
            sum(se.streamer_amount) as host_earnings
          from public.streamer_earnings se
          where se.agency_id = a.id
          group by se.currency
        ) currency_totals
      ), '{}'::jsonb)
    ) order by a.created_at desc)
    from public.agencies a
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.get_owner_agency_directory() from public, anon;
grant execute on function public.get_owner_agency_directory() to authenticated;

-- Restrict security-definer RPC entry points to signed-in users.
revoke all on function public.submit_host_application(text, text) from public, anon;
revoke all on function public.owner_review_host_application(uuid, text, text) from public, anon;
revoke all on function public.lookup_official_agency(text) from public, anon;
revoke all on function public.get_owner_agency_directory() from public, anon;
grant execute on function public.submit_host_application(text, text) to authenticated;
grant execute on function public.owner_review_host_application(uuid, text, text) to authenticated;
grant execute on function public.lookup_official_agency(text) to authenticated;
grant execute on function public.get_owner_agency_directory() to authenticated;

-- Let only authorized Owner/Host Review roles view private KYC files through signed URLs.
drop policy if exists host_kyc_read_owner_or_reviewer on storage.objects;
create policy host_kyc_read_owner_or_reviewer
on storage.objects
for select
to authenticated
using (
  bucket_id = 'host-kyc-private'
  and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_zoonl_owner()
    or public.is_zoonl_admin_allowed('manage_hosts')
    or public.is_zoonl_admin_allowed('review_hosts')
  )
);

-- Prevent direct table inserts from bypassing approved adult KYC.
drop policy if exists host_application_submit on public.host_applications;
create policy host_application_submit
on public.host_applications
for insert
to authenticated
with check (
  auth.uid() = user_id
  and exists (
    select 1
    from public.host_verification_submissions h
    where h.user_id = auth.uid()
      and h.verification_status = 'approved'
      and h.date_of_birth <= (current_date - interval '18 years')::date
      and h.date_of_birth = host_applications.date_of_birth
      and h.id_front_path = host_applications.id_photo_path
      and h.selfie_with_id_path = host_applications.face_with_id_photo_path
  )
);
