BEGIN;
-- Monotonic per-account version for coherent mobile resource snapshots.
ALTER TABLE resources ADD COLUMN resource_version BIGINT NOT NULL DEFAULT 0
    CHECK (resource_version >= 0);
-- An internal game operation may debit its cost at most once.
ALTER TABLE resource_transactions ADD COLUMN operation_id UUID;
CREATE UNIQUE INDEX uq_resource_transactions_operation
    ON resource_transactions (user_id, operation_id) WHERE operation_id IS NOT NULL;
COMMIT;
