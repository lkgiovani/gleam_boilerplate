-- When the latest gateway event applied to a subscription happened. Gateways
-- deliver out of order: an older event must not undo a newer one.
ALTER TABLE subscriptions ADD COLUMN last_event_at TIMESTAMP;

COMMENT ON COLUMN subscriptions.last_event_at IS 'Momento do ultimo evento do gateway aplicado (ordem dos webhooks)';

-- Cleanup of checkouts nobody finished.
CREATE INDEX IF NOT EXISTS idx_subscriptions_incomplete_created
    ON subscriptions(created_at) WHERE status = 'incomplete';

-- A user holds at most one subscription that grants access. The index is
-- created only when the data already respects it, so the migration never
-- fails on an old database; find the offenders with:
--   SELECT user_id, count(*) FROM subscriptions
--    WHERE status IN ('active', 'trialing') GROUP BY 1 HAVING count(*) > 1;
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM subscriptions
         WHERE status IN ('active', 'trialing')
         GROUP BY user_id HAVING count(*) > 1
    ) THEN
        CREATE UNIQUE INDEX uq_subscriptions_one_entitled_per_user
            ON subscriptions(user_id) WHERE status IN ('active', 'trialing');
    ELSE
        RAISE WARNING 'users with more than one entitled subscription: uq_subscriptions_one_entitled_per_user not created';
    END IF;
END $$;
