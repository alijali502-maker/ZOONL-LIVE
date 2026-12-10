-- Bank settlement country is independent from the agency's contact country.
do $$
declare
  v_definition text;
  v_submit_country_check text := 'if p_bank_country <> coalesce(v_app.contact_details->>''country'','''') then raise exception ''BANK_COUNTRY_MUST_MATCH_AGENCY_COUNTRY''; end if;';
  v_update_country_check text := '  if p_bank_country <> coalesce(v_app.contact_details->>''country'','''') then' || chr(10) ||
    '    raise exception ''BANK_COUNTRY_MUST_MATCH_AGENCY_COUNTRY'';' || chr(10) ||
    '  end if;';
  v_required_bank_fields text := 'or v_app.bank_iban is null or v_app.bank_proof_path is null then';
begin
  select pg_get_functiondef('public.submit_agency_documents(uuid,text,text,text,text,text,text,text,text,text,text)'::regprocedure) into v_definition;
  if position('BANK_COUNTRY_MUST_MATCH_AGENCY_COUNTRY' in v_definition)>0 then
    if position(v_submit_country_check in v_definition)=0 then
      raise exception 'Agency document country validation anchor changed; migration stopped.';
    end if;
    v_definition := replace(v_definition, v_submit_country_check, '');
    execute v_definition;
  end if;

  select pg_get_functiondef('public.agency_update_own_payment_details(uuid,text,text,text,text,text,text,text)'::regprocedure) into v_definition;
  if position('BANK_COUNTRY_MUST_MATCH_AGENCY_COUNTRY' in v_definition)>0 then
    if position(v_update_country_check in v_definition)=0 then
      raise exception 'Agency detail country validation anchor changed; migration stopped.';
    end if;
    v_definition := replace(v_definition, v_update_country_check, '');
    execute v_definition;
  end if;

  select pg_get_functiondef('public.owner_review_agency_application(uuid,text,text)'::regprocedure) into v_definition;
  if position('v_app.bank_country is null' in v_definition)=0 then
    if position(v_required_bank_fields in v_definition)=0 then
      raise exception 'Agency approval bank-field validation anchor changed; migration stopped.';
    end if;
    v_definition := replace(v_definition, v_required_bank_fields,
      'or v_app.bank_iban is null or v_app.bank_country is null or v_app.bank_currency is null or v_app.bank_proof_path is null then');
    execute v_definition;
  end if;
end;
$$;
