create or replace function public.zoonl_country_registration_stats()
returns table (
  country text,
  country_code text,
  user_count bigint
)
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if not public.is_zoonl_owner() then
    raise exception 'Owner access required' using errcode = '42501';
  end if;

  return query
  select
    coalesce(nullif(p.country, ''), 'Unknown') as country,
    coalesce(nullif(p.country_code, ''), '—') as country_code,
    count(*)::bigint as user_count
  from public.profiles p
  group by 1, 2
  order by count(*) desc, 1 asc;
end;
$function$;

revoke all on function public.zoonl_country_registration_stats() from public, anon;
grant execute on function public.zoonl_country_registration_stats() to authenticated;
