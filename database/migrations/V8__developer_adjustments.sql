BEGIN;
CREATE TABLE IF NOT EXISTS developer_adjustments (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    operation_id UUID NOT NULL,
    kind VARCHAR(10) NOT NULL CHECK (kind IN ('resource', 'bonus')),
    bonus_id BIGINT REFERENCES bonuses(id),
    delta INTEGER NOT NULL CHECK (delta BETWEEN -1000000000 AND 1000000000 AND delta <> 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, operation_id),
    CHECK ((kind='resource' AND bonus_id IS NULL) OR (kind='bonus' AND bonus_id IS NOT NULL))
);
COMMIT;
