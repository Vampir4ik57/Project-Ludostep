BEGIN;
ALTER TABLE public.items DROP CONSTRAINT IF EXISTS items_item_type_check;
ALTER TABLE public.items ADD CONSTRAINT items_item_type_check CHECK
    (item_type IN ('avatar', 'avatar_frame', 'title', 'profile_background'));

CREATE TABLE daily_resource_accruals (
    user_id BIGINT NOT NULL,
    step_date DATE NOT NULL,
    exchange_rate INTEGER NOT NULL CHECK (exchange_rate > 0),
    multiplier NUMERIC(4,2) NOT NULL DEFAULT 1 CHECK (multiplier IN (1, 1.5, 2)),
    credited_resource BIGINT NOT NULL DEFAULT 0 CHECK (credited_resource >= 0),
    PRIMARY KEY (user_id, step_date),
    FOREIGN KEY (user_id, step_date) REFERENCES daily_steps(user_id, step_date) ON DELETE CASCADE
);
ALTER TABLE resource_transactions ADD COLUMN step_date DATE;
COMMIT;
