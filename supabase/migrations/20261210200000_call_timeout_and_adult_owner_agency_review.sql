-- Short, predictable call ringing window and adult-verified Owner review actions.
do $$
declare
  v_definition text;
  v_owner_check text := 'if auth.uid() is null or not public.is_zoonl_owner() then raise exception ''OWNER_ONLY''; end if;';
  v_adult_check text := E'if not exists(select 1 from public.host_verification_submissions h where h.user_id=auth.uid() and h.verification_status=''approved'' and h.date_of_birth <= (current_date - interval ''18 years'')::date) then raise exception ''ADULT_IDENTITY_VERIFICATION_REQUIRED''; end if;';
begin
  select pg_get_functiondef('public.zoonl_start_private_call(uuid,text)'::regprocedure) into v_definition;
  if position('interval ''45 seconds''' in v_definition)=0 then
    raise exception 'Unexpected start-call timeout definition; migration stopped.';
  end if;
  v_definition := replace(v_definition, 'interval ''45 seconds''', 'interval ''5 seconds''');
  execute v_definition;

  select pg_get_functiondef('public.zoonl_respond_private_call(uuid,boolean)'::regprocedure) into v_definition;
  if position('interval ''45 seconds''' in v_definition)=0 then
    raise exception 'Unexpected respond-call timeout definition; migration stopped.';
  end if;
  v_definition := replace(v_definition, 'interval ''45 seconds''', 'interval ''5 seconds''');
  execute v_definition;

  select pg_get_functiondef('public.owner_set_agency_deposit_status(uuid,text,text)'::regprocedure) into v_definition;
  if position(v_owner_check in v_definition)=0 then
    raise exception 'Owner deposit function authorization pattern changed; migration stopped.';
  end if;
  v_definition := replace(v_definition, v_owner_check, v_owner_check || E'\n ' || v_adult_check);
  execute v_definition;

  select pg_get_functiondef('public.owner_review_agency_application(uuid,text,text)'::regprocedure) into v_definition;
  if position(v_owner_check in v_definition)=0 then
    raise exception 'Owner review function authorization pattern changed; migration stopped.';
  end if;
  v_definition := replace(v_definition, v_owner_check, v_owner_check || E'\n ' || v_adult_check);
  execute v_definition;

  select pg_get_functiondef('public.owner_review_agency_application(uuid,text,text)'::regprocedure) into v_definition;
  if position('APPLICANT_ADULT_IDENTITY_VERIFICATION_REQUIRED' in v_definition)=0 then
    v_definition := replace(
      v_definition,
      'if not found then raise exception ''APPLICATION_NOT_FOUND''; end if;',
      'if not found then raise exception ''APPLICATION_NOT_FOUND''; end if;' || E'\\n if not exists(select 1 from public.host_verification_submissions h where h.user_id=v_app.applicant_id and h.verification_status=''approved'' and h.date_of_birth <= (current_date - interval ''18 years'')::date) then raise exception ''APPLICANT_ADULT_IDENTITY_VERIFICATION_REQUIRED''; end if;'
    );
    execute v_definition;
  end if;
end;
$$;
