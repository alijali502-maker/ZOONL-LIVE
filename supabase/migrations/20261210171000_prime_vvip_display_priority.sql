create or replace function public.get_public_chat_badges(p_user_ids uuid[])
returns table(user_id uuid,badge_code text)
language sql stable security definer set search_path to 'pg_catalog','public','auth'
as $function$
select requested.user_id,
 case when membership.prime_tier_id in (5,7,8,9) then 'VVIP'
      when exists(select 1 from public.zoonl_user_trials t where t.user_id=requested.user_id and t.trial_status='active' and t.svip_active=true and t.expires_at>now()) then 'SVIP'
      when membership.prime_tier_id in (4,6) then 'SVIP'
      when membership.prime_tier_id between 1 and 3 then 'VIP' else 'NONE' end
from (select distinct unnest(coalesce(p_user_ids,'{}'::uuid[])) user_id) requested
left join lateral (select m.prime_tier_id from public.user_prime_memberships m
 where m.user_id=requested.user_id and m.is_active=true and (m.expires_at is null or m.expires_at>now())
 order by case when m.prime_tier_id in (5,7,8,9) then 3 when m.prime_tier_id in (4,6) then 2 else 1 end desc,
 m.expires_at desc nulls last limit 1) membership on true
where auth.uid() is not null;
$function$;

create or replace function public.get_public_chat_styles(p_user_ids uuid[])
returns table(user_id uuid,tier_code text,tier_label text,chat_color_hex text,frame_media_url text,frame_color_hex text)
language sql stable security definer set search_path to 'pg_catalog','public','auth'
as $function$
select requested.user_id,
 case when membership.has_vvip then 'VVIP'
      when exists(select 1 from public.zoonl_user_trials t where t.user_id=requested.user_id and t.trial_status='active' and t.svip_active=true and t.expires_at>now()) then 'SVIP'
      when membership.has_svip then 'SVIP' when membership.has_vip then 'VIP' else 'NONE' end,
 case when membership.has_vvip then 'VVIP'
      when exists(select 1 from public.zoonl_user_trials t where t.user_id=requested.user_id and t.trial_status='active' and t.svip_active=true and t.expires_at>now()) then 'SVIP'
      when membership.has_svip then 'SVIP' when membership.has_vip then 'VIP' else '' end,
 case when membership.has_vvip then '#F4F2FF,#A8D9FF,#5941C9'
      when membership.has_svip or exists(select 1 from public.zoonl_user_trials t where t.user_id=requested.user_id and t.trial_status='active' and t.svip_active=true and t.expires_at>now()) then '#FFF0F2,#FF3154,#B50027'
      when membership.has_vip then '#FFF1C9,#E5A83D,#805019'
      when chat_baggage.id is not null then nullif(chat_cosmetic.color_theme_hex,'')
      else '#E4D0AA,#98734A,#45301F' end,
 case when frame_baggage.id is not null then frame_cosmetic.media_url end,
 case when frame_baggage.id is not null then frame_cosmetic.color_theme_hex end
from (select distinct unnest(coalesce(p_user_ids,'{}'::uuid[])) user_id) requested
left join lateral (select bool_or(m.prime_tier_id in (5,7,8,9)) has_vvip,bool_or(m.prime_tier_id in (4,6)) has_svip,bool_or(m.prime_tier_id between 1 and 3) has_vip
 from public.user_prime_memberships m where m.user_id=requested.user_id and m.is_active=true and (m.expires_at is null or m.expires_at>now())) membership on true
left join public.zoonl_live_active_styles active_style on active_style.user_id=requested.user_id and active_style.project_name='ZOONL LIVE'
left join public.zoonl_live_user_baggage chat_baggage on chat_baggage.user_id=requested.user_id and chat_baggage.project_name='ZOONL LIVE'
 and chat_baggage.zoonl_item_code=active_style.active_chat_bubble_code and chat_baggage.item_type='CHAT_BUBBLE' and chat_baggage.is_equipped=true
 and (chat_baggage.expires_at is null or chat_baggage.expires_at>now())
left join public.zoonl_live_cosmetics chat_cosmetic on chat_cosmetic.project_name='ZOONL LIVE' and chat_cosmetic.zoonl_item_code=active_style.active_chat_bubble_code
 and chat_cosmetic.item_type='CHAT_BUBBLE' and chat_cosmetic.is_active=true
left join public.zoonl_live_user_baggage frame_baggage on frame_baggage.user_id=requested.user_id and frame_baggage.project_name='ZOONL LIVE'
 and frame_baggage.zoonl_item_code=active_style.active_frame_code and frame_baggage.item_type='AVATAR_FRAME' and frame_baggage.is_equipped=true
 and (frame_baggage.expires_at is null or frame_baggage.expires_at>now())
left join public.zoonl_live_cosmetics frame_cosmetic on frame_cosmetic.project_name='ZOONL LIVE' and frame_cosmetic.zoonl_item_code=active_style.active_frame_code
 and frame_cosmetic.item_type='AVATAR_FRAME' and frame_cosmetic.is_active=true
where auth.uid() is not null;
$function$;