-- Public profile privacy defaults to visible; users can hide their lists or bag.
alter table public.user_public_profiles
  add column if not exists follow_lists_private boolean not null default false,
  add column if not exists bag_is_private boolean not null default false;

create or replace function public.get_public_user_bag(p_user_id uuid)
returns table (
  zoonl_item_code text,
  item_name text,
  item_type text,
  media_url text,
  is_animated_video boolean,
  is_equipped boolean,
  expires_at timestamptz
)
language sql
stable
security definer
set search_path = public
as $$
  select c.zoonl_item_code,
         c.zoonl_item_name,
         c.item_type,
         c.media_url,
         c.is_animated_video,
         b.is_equipped,
         b.expires_at
  from public.zoonl_live_user_baggage b
  join public.zoonl_live_cosmetics c
    on c.project_name = b.project_name
   and c.zoonl_item_code = b.zoonl_item_code
  left join public.user_public_profiles upp
    on upp.user_id = p_user_id
  where b.user_id = p_user_id
    and b.project_name = 'ZOONL LIVE'
    and (b.expires_at is null or b.expires_at > now())
    and coalesce(upp.bag_is_private, false) = false
  order by b.is_equipped desc, b.created_at desc;
$$;

revoke all on function public.get_public_user_bag(uuid) from public;
grant execute on function public.get_public_user_bag(uuid) to authenticated;
