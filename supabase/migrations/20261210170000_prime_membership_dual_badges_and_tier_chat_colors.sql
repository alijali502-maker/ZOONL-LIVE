-- Keep VIP, SVIP and VVIP memberships independently active.
-- Existing coin prices and duration_days are intentionally unchanged.
update public.prime_tiers
set benefits = jsonb_set(
  jsonb_set(
    jsonb_set(coalesce(benefits,'{}'::jsonb), '{chat_color}', to_jsonb(
      case
        when id in (4,6) then '#FFF0F2,#FF3154,#B50027'
        when id in (5,7,8,9) then '#F4F2FF,#A8D9FF,#5941C9'
        when id between 1 and 3 then '#FFF1C9,#E5A83D,#805019'
        else coalesce(benefits->>'chat_color','#E4D0AA,#98734A,#45301F')
      end
    ), true),
    '{badge_asset}', to_jsonb(
      case
        when id in (4,6) then 'SVIP/1796898010630.png'
        when id in (5,7,8,9) then 'SVIP/1796897553566.png'
        else coalesce(benefits->>'badge_asset','')
      end
    ), true),
    '{chat_tier}', to_jsonb(
      case when id in (4,6) then 'SVIP'
           when id in (5,7,8,9) then 'VVIP'
           when id between 1 and 3 then 'VIP'
           else coalesce(benefits->>'chat_tier','') end
    ), true
  )
where id in (1,2,3,4,5,6,7,8,9);

create or replace function public.buy_zoonl_prime_tier(p_tier_id integer)
returns jsonb language plpgsql security definer
set search_path to 'pg_catalog','public','auth'
as $function$
declare
  v_user uuid := auth.uid();
  v_tier public.prime_tiers%rowtype;
  v_membership_id uuid;
  v_expires_at timestamptz;
begin
  if v_user is null then raise exception 'LOGIN_REQUIRED'; end if;
  select * into v_tier from public.prime_tiers where id=p_tier_id and is_active=true for update;
  if not found then raise exception 'PRIME_TIER_NOT_AVAILABLE'; end if;
  if exists (select 1 from public.user_prime_memberships
    where user_id=v_user and prime_tier_id=p_tier_id and is_active=true
      and (expires_at is null or expires_at>now())) then raise exception 'PRIME_ALREADY_ACTIVE'; end if;
  if coalesce(v_tier.coin_price,0)>0 then
    update public.wallets set coins=coins-v_tier.coin_price,updated_at=now()
      where user_id=v_user and coins>=v_tier.coin_price;
    if not found then raise exception 'INSUFFICIENT_COINS'; end if;
  end if;
  update public.user_prime_memberships set is_active=false
   where user_id=v_user and is_active=true and (
     (v_tier.id in (1,2,3) and prime_tier_id in (1,2,3))
     or (v_tier.id in (4,6) and prime_tier_id in (4,6))
     or (v_tier.id in (5,7,8,9) and prime_tier_id in (5,7,8,9))
   );
  insert into public.user_prime_memberships(user_id,prime_tier_id,started_at,expires_at,is_active)
  values(v_user,v_tier.id,now(),now()+make_interval(days=>v_tier.duration_days),true)
  returning id,expires_at into v_membership_id,v_expires_at;
  if coalesce(v_tier.coin_price,0)>0 then
    insert into public.wallet_transactions(user_id,transaction_type,currency,amount,reference_id,description)
    values(v_user,'prime_purchase','coins',-v_tier.coin_price,v_membership_id,'Purchased '||v_tier.tier_name);
  end if;
  return jsonb_build_object('success',true,'membership_id',v_membership_id,
    'tier_id',v_tier.id,'tier_name',v_tier.tier_name,'expires_at',v_expires_at,'coin_price',v_tier.coin_price);
end;
$function$;

create or replace function public.get_public_chat_styles(p_user_ids uuid[])
returns table(user_id uuid,tier_code text,tier_label text,chat_color_hex text,frame_media_url text,frame_color_hex text)
language sql stable security definer set search_path to 'pg_catalog','public','auth'
as $function$
select requested.user_id,
 case when exists(select 1 from public.zoonl_user_trials t where t.user_id=requested.user_id
   and t.trial_status='active' and t.svip_active=true and t.expires_at>now()) then 'SVIP'
      when membership.has_vvip then 'VVIP' when membership.has_svip then 'SVIP'
      when membership.has_vip then 'VIP' else 'NONE' end,
 case when exists(select 1 from public.zoonl_user_trials t where t.user_id=requested.user_id
   and t.trial_status='active' and t.svip_active=true and t.expires_at>now()) then 'SVIP'
      when membership.has_vvip then 'VVIP' when membership.has_svip then 'SVIP'
      when membership.has_vip then 'VIP' else '' end,
 case when membership.has_vvip then '#F4F2FF,#A8D9FF,#5941C9'
      when membership.has_svip or exists(select 1 from public.zoonl_user_trials t where t.user_id=requested.user_id
       and t.trial_status='active' and t.svip_active=true and t.expires_at>now()) then '#FFF0F2,#FF3154,#B50027'
      when membership.has_vip then '#FFF1C9,#E5A83D,#805019'
      when chat_baggage.id is not null then nullif(chat_cosmetic.color_theme_hex,'')
      else '#E4D0AA,#98734A,#45301F' end,
 case when frame_baggage.id is not null then frame_cosmetic.media_url end,
 case when frame_baggage.id is not null then frame_cosmetic.color_theme_hex end
from (select distinct unnest(coalesce(p_user_ids,'{}'::uuid[])) user_id) requested
left join lateral (select bool_or(m.prime_tier_id in (5,7,8,9)) has_vvip,
 bool_or(m.prime_tier_id in (4,6)) has_svip,bool_or(m.prime_tier_id between 1 and 3) has_vip
 from public.user_prime_memberships m where m.user_id=requested.user_id and m.is_active=true
 and (m.expires_at is null or m.expires_at>now())) membership on true
left join public.zoonl_live_active_styles active_style on active_style.user_id=requested.user_id and active_style.project_name='ZOONL LIVE'
left join public.zoonl_live_user_baggage chat_baggage on chat_baggage.user_id=requested.user_id
 and chat_baggage.project_name='ZOONL LIVE' and chat_baggage.zoonl_item_code=active_style.active_chat_bubble_code
 and chat_baggage.item_type='CHAT_BUBBLE' and chat_baggage.is_equipped=true
 and (chat_baggage.expires_at is null or chat_baggage.expires_at>now())
left join public.zoonl_live_cosmetics chat_cosmetic on chat_cosmetic.project_name='ZOONL LIVE'
 and chat_cosmetic.zoonl_item_code=active_style.active_chat_bubble_code
 and chat_cosmetic.item_type='CHAT_BUBBLE' and chat_cosmetic.is_active=true
left join public.zoonl_live_user_baggage frame_baggage on frame_baggage.user_id=requested.user_id
 and frame_baggage.project_name='ZOONL LIVE' and frame_baggage.zoonl_item_code=active_style.active_frame_code
 and frame_baggage.item_type='AVATAR_FRAME' and frame_baggage.is_equipped=true
 and (frame_baggage.expires_at is null or frame_baggage.expires_at>now())
left join public.zoonl_live_cosmetics frame_cosmetic on frame_cosmetic.project_name='ZOONL LIVE'
 and frame_cosmetic.zoonl_item_code=active_style.active_frame_code
 and frame_cosmetic.item_type='AVATAR_FRAME' and frame_cosmetic.is_active=true
where auth.uid() is not null;
$function$;

create or replace function public.get_public_membership_badges(p_user_ids uuid[])
returns table(user_id uuid,badge_code text,expires_at timestamptz,priority integer)
language sql stable security definer set search_path to 'pg_catalog','public','auth'
as $function$
select m.user_id,case when m.prime_tier_id in (5,7,8,9) then 'VVIP'
 when m.prime_tier_id in (4,6) then 'SVIP' else 'VIP' end,m.expires_at,
 case when m.prime_tier_id in (5,7,8,9) then 3 when m.prime_tier_id in (4,6) then 2 else 1 end
from public.user_prime_memberships m
where auth.uid() is not null and m.user_id=any(coalesce(p_user_ids,'{}'::uuid[]))
 and m.is_active=true and (m.expires_at is null or m.expires_at>now())
union all
select t.user_id,'SVIP',t.expires_at,2 from public.zoonl_user_trials t
where auth.uid() is not null and t.user_id=any(coalesce(p_user_ids,'{}'::uuid[]))
 and t.trial_status='active' and t.svip_active=true and t.expires_at>now()
 and not exists(select 1 from public.user_prime_memberships m where m.user_id=t.user_id
  and m.is_active=true and m.prime_tier_id in (4,6) and (m.expires_at is null or m.expires_at>now()));
$function$;
revoke all on function public.get_public_membership_badges(uuid[]) from public;
grant execute on function public.get_public_membership_badges(uuid[]) to authenticated;
