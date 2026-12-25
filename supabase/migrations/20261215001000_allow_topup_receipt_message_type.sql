-- Top-up receipts are delivered through private_messages with message_type = 'topup'.
-- Permit this existing system message type so agency sales and manual approvals
-- do not roll back wallet and stock updates at the final notification insert.
alter table public.private_messages drop constraint if exists private_messages_message_type_check;
alter table public.private_messages
  add constraint private_messages_message_type_check
  check (message_type = any (array['text'::text,'image'::text,'video'::text,'audio'::text,'topup'::text]));
