\encoding UTF8

BEGIN;

-- Ensure the server-backed inventory contains the reward items used by tasks.
INSERT INTO rarities(name, sort_order, color_code, description) VALUES
    ('Обычный', 1, '#9CA3AF', 'Обычная редкость'),
    ('Редкий', 2, '#38BDF8', 'Редкая редкость'),
    ('Эпический', 3, '#C084FC', 'Эпическая редкость'),
    ('Легендарный', 4, '#EAB308', 'Легендарная редкость')
ON CONFLICT (name) DO UPDATE SET
    sort_order = EXCLUDED.sort_order,
    color_code = EXCLUDED.color_code,
    description = EXCLUDED.description;

CREATE UNIQUE INDEX IF NOT EXISTS uq_bonuses_code ON bonuses(code);

-- The first economy migration used duration_seconds plus a generated
-- duration_days column. The repository's V6 schema uses duration_days only.
-- Support both layouts without dropping or rewriting existing bonus IDs.
DO $$
BEGIN
    IF EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'bonuses'
          AND column_name = 'duration_seconds'
    ) THEN
        EXECUTE $seed_seconds$
            INSERT INTO bonuses(
                code, name, description, bonus_type, effect_value,
                duration_seconds, is_active, image_url, rarity_id
            )
            SELECT
                catalog.code,
                catalog.name,
                catalog.description,
                catalog.bonus_type,
                catalog.effect_value,
                catalog.duration_days * 86400,
                TRUE,
                catalog.image_url,
                rarities.id
            FROM (
                VALUES
                    ('MULTIPLIER_15_1D', 'Множитель ×1,5', 'На 1 календарный день', 'resource', 1.5, 1, 'Обычный', 'assets/inventory/multiplier_15.png'),
                    ('MULTIPLIER_15_2D', 'Множитель ×1,5', 'На 2 календарных дня', 'resource', 1.5, 2, 'Редкий', 'assets/inventory/multiplier_15.png'),
                    ('MULTIPLIER_15_3D', 'Множитель ×1,5', 'На 3 календарных дня', 'resource', 1.5, 3, 'Эпический', 'assets/inventory/multiplier_15.png'),
                    ('MULTIPLIER_20_1D', 'Множитель ×2', 'На 1 календарный день', 'resource', 2.0, 1, 'Редкий', 'assets/inventory/multiplier_20.png'),
                    ('MULTIPLIER_20_2D', 'Множитель ×2', 'На 2 календарных дня', 'resource', 2.0, 2, 'Эпический', 'assets/inventory/multiplier_20.png'),
                    ('MULTIPLIER_20_3D', 'Множитель ×2', 'На 3 календарных дня', 'resource', 2.0, 3, 'Легендарный', 'assets/inventory/multiplier_20.png'),
                    ('STREAK_FREEZE', 'Заморозка серии', 'Защищает один пропущенный календарный день', 'freezing', 1.0, 1, 'Редкий', 'assets/inventory/streak_freeze.png')
            ) AS catalog(code, name, description, bonus_type, effect_value, duration_days, rarity_name, image_url)
            JOIN rarities ON rarities.name = catalog.rarity_name
            ON CONFLICT (code) DO UPDATE SET
                name = EXCLUDED.name,
                description = EXCLUDED.description,
                bonus_type = EXCLUDED.bonus_type,
                effect_value = EXCLUDED.effect_value,
                duration_seconds = EXCLUDED.duration_seconds,
                is_active = TRUE,
                image_url = EXCLUDED.image_url,
                rarity_id = EXCLUDED.rarity_id
        $seed_seconds$;
    ELSE
        EXECUTE $seed_days$
            INSERT INTO bonuses(
                code, name, description, bonus_type, effect_value,
                duration_days, is_active, image_url, rarity_id
            )
            SELECT
                catalog.code,
                catalog.name,
                catalog.description,
                catalog.bonus_type,
                catalog.effect_value,
                catalog.duration_days,
                TRUE,
                catalog.image_url,
                rarities.id
            FROM (
                VALUES
                    ('MULTIPLIER_15_1D', 'Множитель ×1,5', 'На 1 календарный день', 'resource', 1.5, 1, 'Обычный', 'assets/inventory/multiplier_15.png'),
                    ('MULTIPLIER_15_2D', 'Множитель ×1,5', 'На 2 календарных дня', 'resource', 1.5, 2, 'Редкий', 'assets/inventory/multiplier_15.png'),
                    ('MULTIPLIER_15_3D', 'Множитель ×1,5', 'На 3 календарных дня', 'resource', 1.5, 3, 'Эпический', 'assets/inventory/multiplier_15.png'),
                    ('MULTIPLIER_20_1D', 'Множитель ×2', 'На 1 календарный день', 'resource', 2.0, 1, 'Редкий', 'assets/inventory/multiplier_20.png'),
                    ('MULTIPLIER_20_2D', 'Множитель ×2', 'На 2 календарных дня', 'resource', 2.0, 2, 'Эпический', 'assets/inventory/multiplier_20.png'),
                    ('MULTIPLIER_20_3D', 'Множитель ×2', 'На 3 календарных дня', 'resource', 2.0, 3, 'Легендарный', 'assets/inventory/multiplier_20.png'),
                    ('STREAK_FREEZE', 'Заморозка серии', 'Защищает один пропущенный календарный день', 'freezing', 1.0, 1, 'Редкий', 'assets/inventory/streak_freeze.png')
            ) AS catalog(code, name, description, bonus_type, effect_value, duration_days, rarity_name, image_url)
            JOIN rarities ON rarities.name = catalog.rarity_name
            ON CONFLICT (code) DO UPDATE SET
                name = EXCLUDED.name,
                description = EXCLUDED.description,
                bonus_type = EXCLUDED.bonus_type,
                effect_value = EXCLUDED.effect_value,
                duration_days = EXCLUDED.duration_days,
                is_active = TRUE,
                image_url = EXCLUDED.image_url,
                rarity_id = EXCLUDED.rarity_id
        $seed_days$;
    END IF;
END $$;

-- One row per task and period is the idempotency boundary.
CREATE TABLE IF NOT EXISTS task_reward_claims (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL
        REFERENCES users(id) ON DELETE CASCADE,
    task_code VARCHAR(40) NOT NULL
        CHECK (task_code IN (
            'daily_goal',
            'walking_time',
            'short_route',
            'researcher',
            'consistency'
        )),
    period_start DATE NOT NULL,
    reward_type VARCHAR(16) NOT NULL
        CHECK (reward_type IN ('resource', 'bonus')),
    resource_amount BIGINT,
    bonus_id BIGINT REFERENCES bonuses(id) ON DELETE RESTRICT,
    claimed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_task_reward_claim
        UNIQUE (user_id, task_code, period_start),
    CONSTRAINT ck_task_reward_claim_payload CHECK (
        (reward_type = 'resource'
            AND resource_amount IS NOT NULL
            AND resource_amount > 0
            AND bonus_id IS NULL)
        OR
        (reward_type = 'bonus'
            AND resource_amount IS NULL
            AND bonus_id IS NOT NULL)
    )
);

CREATE INDEX IF NOT EXISTS idx_task_reward_claims_user_period
    ON task_reward_claims(user_id, period_start DESC);

COMMIT;
