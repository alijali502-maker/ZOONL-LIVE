-- Allow non-top-up admin permissions to retain zero coin limits.
-- Top-up permission still requires a positive per-transaction limit and
-- a daily limit greater than or equal to that transaction limit.
ALTER TABLE public.owner_admin_permissions
  DROP CONSTRAINT IF EXISTS owner_admin_topup_limits_positive;

ALTER TABLE public.owner_admin_permissions
  ADD CONSTRAINT owner_admin_topup_limits_positive
  CHECK (
    (
      permission_key = 'manage_topups'
      AND max_coins_per_transaction > 0
      AND daily_coin_limit >= max_coins_per_transaction
    )
    OR
    (
      permission_key <> 'manage_topups'
      AND max_coins_per_transaction >= 0
      AND daily_coin_limit >= 0
    )
  );
