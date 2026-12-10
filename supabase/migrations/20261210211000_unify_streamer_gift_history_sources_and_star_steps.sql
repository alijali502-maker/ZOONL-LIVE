create or replace view public.streamer_gifting_history as
select
  gs.receiver_id as streamer_id,
  gs.sender_id,
  coalesce(sp.display_name, sp.username) as sender_name,
  gs.total_coins as coins_sent,
  gs.created_at as sent_at
from public.gift_sends gs
left join public.profiles sp on sp.id = gs.sender_id
union all
select
  z.receiver_id as streamer_id,
  z.sender_id,
  coalesce(sp.display_name, sp.username) as sender_name,
  z.coins_spent as coins_sent,
  z.created_at as sent_at
from public.zoonl_live_gift_transactions z
left join public.profiles sp on sp.id = z.sender_id
where z.status = 'ZOONL_LIVE_COMPLETED';

create or replace view public.streamer_gifting_summary as
with all_sends as (
  select receiver_id as streamer_id, total_coins as coins_sent, created_at
  from public.gift_sends
  union all
  select receiver_id as streamer_id, coins_spent as coins_sent, created_at
  from public.zoonl_live_gift_transactions
  where status = 'ZOONL_LIVE_COMPLETED'
)
select
  p.id as streamer_id,
  coalesce(sum(s.coins_sent) filter (where s.created_at >= date_trunc('day', now())), 0::numeric) as daily_coins,
  coalesce(sum(s.coins_sent) filter (where s.created_at >= date_trunc('week', now())), 0::numeric) as weekly_coins,
  coalesce(sum(s.coins_sent) filter (where s.created_at >= date_trunc('month', now())), 0::numeric) as monthly_coins,
  case
    when coalesce(sum(s.coins_sent) filter (where s.created_at >= date_trunc('day', now())), 0::numeric) >= 25000 then '5 STAR'
    when coalesce(sum(s.coins_sent) filter (where s.created_at >= date_trunc('day', now())), 0::numeric) >= 20000 then '4 STAR'
    when coalesce(sum(s.coins_sent) filter (where s.created_at >= date_trunc('day', now())), 0::numeric) >= 15000 then '3 STAR'
    when coalesce(sum(s.coins_sent) filter (where s.created_at >= date_trunc('day', now())), 0::numeric) >= 10000 then '2 STAR'
    when coalesce(sum(s.coins_sent) filter (where s.created_at >= date_trunc('day', now())), 0::numeric) >= 5000 then '1 STAR'
    else 'NO STAR'
  end as star_rank
from public.profiles p
left join all_sends s on s.streamer_id = p.id
group by p.id;
