BEGIN;

-- Welcome gifts are created only by the registration flow. Existing accounts
-- are deliberately not backfilled and therefore do not receive this gift.
CREATE TABLE IF NOT EXISTS welcome_gifts (
    user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    resource_amount BIGINT NOT NULL DEFAULT 200 CHECK (resource_amount = 200),
    granted_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    acknowledged_at TIMESTAMPTZ
);

-- Keep a per-game-day copy of the user's target. The server uses this value
-- when it automatically evaluates a task after its day has ended.
CREATE TABLE IF NOT EXISTS task_daily_goals (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    goal_date DATE NOT NULL,
    daily_goal INTEGER NOT NULL
        CHECK (daily_goal BETWEEN 5000 AND 15000 AND daily_goal % 500 = 0),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, goal_date)
);

-- Existing historical days have no server-side goal snapshot. Use the app's
-- default goal for those legacy rows; new days are saved by the mobile app.
INSERT INTO task_daily_goals(user_id, goal_date, daily_goal)
SELECT user_id, step_date, 10000
FROM daily_steps
ON CONFLICT (user_id, goal_date) DO NOTHING;

ALTER TABLE task_reward_claims
    ADD COLUMN IF NOT EXISTS claim_source VARCHAR(12) NOT NULL DEFAULT 'manual';

ALTER TABLE task_reward_claims
    ADD COLUMN IF NOT EXISTS notification_seen_at TIMESTAMPTZ;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conname = 'ck_task_reward_claim_source'
          AND conrelid = 'task_reward_claims'::regclass
    ) THEN
        ALTER TABLE task_reward_claims
            ADD CONSTRAINT ck_task_reward_claim_source
            CHECK (claim_source IN ('manual', 'automatic'));
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_task_reward_auto_pending
    ON task_reward_claims(user_id, claimed_at)
    WHERE claim_source = 'automatic' AND notification_seen_at IS NULL;

-- Auto-collection starts with the day this migration is installed. Weekly
-- collection starts with the next complete Monday-to-Sunday period, avoiding
-- surprise retroactive rewards for a partially elapsed week.
CREATE TABLE IF NOT EXISTS task_reward_auto_collection_config (
    singleton_key SMALLINT PRIMARY KEY CHECK (singleton_key = 1),
    daily_enabled_from DATE NOT NULL,
    weekly_enabled_from DATE NOT NULL
);

INSERT INTO task_reward_auto_collection_config(
    singleton_key, daily_enabled_from, weekly_enabled_from
)
VALUES (
    1,
    CURRENT_DATE,
    date_trunc('week', CURRENT_DATE)::date + 7
)
ON CONFLICT (singleton_key) DO NOTHING;

COMMIT;
