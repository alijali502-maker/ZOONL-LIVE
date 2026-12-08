revoke all on function public.sync_friendship_from_follow() from public, anon, authenticated;
revoke all on function public.sync_zoonl_public_profile_from_profile() from public, anon, authenticated;

create index if not exists user_follows_following_lookup_idx
  on public.user_follows (following_id, follower_id);
create index if not exists private_messages_sender_receiver_created_idx
  on public.private_messages (sender_id, receiver_id, created_at);
create index if not exists private_messages_receiver_sender_created_idx
  on public.private_messages (receiver_id, sender_id, created_at);

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = 'private_messages'
     ) then
    alter publication supabase_realtime add table public.private_messages;
  end if;
end;
$$;