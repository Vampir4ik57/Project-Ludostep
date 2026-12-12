\encoding UTF8
BEGIN;

-- Achievement catalog schema expected by AchievementService.
-- Keep legacy rows and IDs; only catalog rows with a code are exposed by the new API.
ALTER TABLE public.achievements
    ADD COLUMN IF NOT EXISTS code VARCHAR(64);

ALTER TABLE public.achievements
    ADD COLUMN IF NOT EXISTS tier VARCHAR(16);

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'ck_achievements_tier'
          AND conrelid = 'public.achievements'::regclass
    ) THEN
        ALTER TABLE public.achievements
            ADD CONSTRAINT ck_achievements_tier
            CHECK (tier IS NULL OR tier IN ('BRONZE', 'SILVER', 'GOLD'));
    END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_achievements_code
    ON public.achievements(code);

-- Persist actual payout for idempotent replies even after reward balancing.
ALTER TABLE public.user_achievements
    ADD COLUMN IF NOT EXISTS claimed_resource_amount BIGINT;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'ck_user_achievements_claimed_resource_amount'
          AND conrelid = 'public.user_achievements'::regclass
    ) THEN
        ALTER TABLE public.user_achievements
            ADD CONSTRAINT ck_user_achievements_claimed_resource_amount
            CHECK (claimed_resource_amount IS NULL OR claimed_resource_amount > 0);
    END IF;
END $$;

DO $$
DECLARE
    entry RECORD;
    new_reward_id BIGINT;
BEGIN
    FOR entry IN
        SELECT * FROM (VALUES
            ('STEPS_100K', 'STEPS', 'BRONZE', 100000, 100, '100 тысяч шагов', 'steps_bronze'),
            ('STEPS_1M', 'STEPS', 'SILVER', 1000000, 500, '1 миллион шагов', 'steps_silver'),
            ('STEPS_10M', 'STEPS', 'GOLD', 10000000, 1000, '10 миллионов шагов', 'steps_gold'),
            ('STREAK_7', 'STREAK', 'BRONZE', 7, 100, 'Серия 7 дней', 'streak_bronze'),
            ('STREAK_30', 'STREAK', 'SILVER', 30, 500, 'Серия 30 дней', 'streak_silver'),
            ('STREAK_100', 'STREAK', 'GOLD', 100, 1000, 'Серия 100 дней', 'streak_gold'),
            ('TASKS_10', 'TASKS', 'BRONZE', 10, 100, '10 выполненных заданий', 'tasks_bronze'),
            ('TASKS_50', 'TASKS', 'SILVER', 50, 500, '50 выполненных заданий', 'tasks_silver'),
            ('TASKS_100', 'TASKS', 'GOLD', 100, 1000, '100 выполненных заданий', 'tasks_gold'),
            ('WHEEL_10', 'WHEEL_SPINS', 'BRONZE', 10, 100, '10 вращений колеса', 'wheel_bronze'),
            ('WHEEL_50', 'WHEEL_SPINS', 'SILVER', 50, 500, '50 вращений колеса', 'wheel_silver'),
            ('WHEEL_100', 'WHEEL_SPINS', 'GOLD', 100, 1000, '100 вращений колеса', 'wheel_gold'),
            ('MAIN_ROUTE_1', 'MAIN_QUESTS', 'GOLD', 1, 1000, '1 основной маршрут', 'main_route_gold'),
            ('MAIN_ROUTE_2', 'MAIN_QUESTS', 'GOLD', 2, 1000, '2 основных маршрута', 'main_route_gold'),
            ('MAIN_ROUTE_3', 'MAIN_QUESTS', 'GOLD', 3, 1000, '3 основных маршрута', 'main_route_gold')
        ) AS seed(code, category, tier, target, amount, title, icon)
    LOOP
        -- Do not duplicate catalog rows or overwrite reward values balanced later.
        IF NOT EXISTS (
            SELECT 1 FROM public.achievements a WHERE a.code = entry.code
        ) THEN
            INSERT INTO public.reward_catalog(name, reward_type, resource_amount)
            VALUES ('Достижение: ' || entry.title, 'resource', entry.amount)
            RETURNING id INTO new_reward_id;

            INSERT INTO public.achievements(
                code, name, description, icon_url,
                achievement_type, tier, target_value, reward_id, is_active
            )
            VALUES (
                entry.code,
                entry.title,
                entry.title,
                'assets/achievements/' || entry.icon || '.png',
                entry.category,
                entry.tier,
                entry.target,
                new_reward_id,
                TRUE
            );
        END IF;
    END LOOP;
END $$;

COMMIT;
