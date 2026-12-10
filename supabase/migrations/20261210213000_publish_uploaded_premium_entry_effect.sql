insert into public.zoonl_live_cosmetics
  (project_name,zoonl_item_code,zoonl_item_name,item_type,is_animated_video,media_url,color_theme_hex,coin_price,min_level_req,reward_points,is_active,sort_order)
select
  'ZOONL LIVE',
  'ZOONL_ENT_16',
  'ZOONL LIVE Premium Entry',
  'ENTRY_EFFECT',
  true,
  'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/User%20entry/20261209_135520969.mp4',
  '#D8A84E',
  200000,
  1,
  0,
  true,
  56
where not exists (
  select 1 from public.zoonl_live_cosmetics
   where project_name='ZOONL LIVE'
     and zoonl_item_code='ZOONL_ENT_16'
);
