\encoding UTF8

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Extend the existing cosmetic catalog without deleting legacy avatars.
-- ---------------------------------------------------------------------------
ALTER TABLE public.items ADD COLUMN IF NOT EXISTS code VARCHAR(80);

-- V4 already introduced these values in the current project. Re-apply the
-- constraint defensively so this migration also works on databases created
-- from the original schema before V4 was run.
ALTER TABLE public.items DROP CONSTRAINT IF EXISTS items_item_type_check;
ALTER TABLE public.items DROP CONSTRAINT IF EXISTS ck_items_item_type_ludostep;
ALTER TABLE public.items ADD CONSTRAINT ck_items_item_type_ludostep
    CHECK (item_type IN ('avatar', 'avatar_frame', 'title', 'profile_background'));

CREATE UNIQUE INDEX IF NOT EXISTS uq_items_code
    ON public.items(code) WHERE code IS NOT NULL;

ALTER TABLE public.user_inventory
    ADD COLUMN IF NOT EXISTS obtained_rarity_id BIGINT
        REFERENCES public.rarities(id) ON DELETE RESTRICT;

-- ---------------------------------------------------------------------------
-- 2. Wheel configuration and the exact category/rarity odds from Figma.
-- ---------------------------------------------------------------------------
ALTER TABLE public.wheels ADD COLUMN IF NOT EXISTS code VARCHAR(40);
CREATE UNIQUE INDEX IF NOT EXISTS uq_wheels_code
    ON public.wheels(code) WHERE code IS NOT NULL;

INSERT INTO public.wheels(code, name, description, spin_cost, is_active)
VALUES (
    'ADVENTURE',
    'Колесо приключений',
    'Основное колесо наград Ludo-Step',
    100,
    TRUE
)
ON CONFLICT (code) WHERE code IS NOT NULL DO UPDATE SET
    name = EXCLUDED.name,
    description = EXCLUDED.description,
    spin_cost = EXCLUDED.spin_cost,
    is_active = EXCLUDED.is_active;

CREATE TABLE IF NOT EXISTS public.wheel_prize_categories (
    code VARCHAR(40) PRIMARY KEY,
    display_name VARCHAR(100) NOT NULL,
    weight INTEGER NOT NULL CHECK (weight >= 0),
    sort_order INTEGER NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

INSERT INTO public.wheel_prize_categories(code, display_name, weight, sort_order, is_active)
VALUES
    ('resource', 'Очки обмена', 25, 1, TRUE),
    ('multiplier_15', 'Модификатор ×1,5', 16, 2, TRUE),
    ('multiplier_20', 'Модификатор ×2', 10, 3, TRUE),
    ('streak_freeze', 'Заморозка серии', 14, 4, TRUE),
    ('profile_frame', 'Рамка профиля', 15, 5, TRUE),
    ('profile_background', 'Фон профиля', 10, 6, TRUE),
    ('title', 'Титул', 5, 7, TRUE),
    ('route', 'Находка / маршрут', 5, 8, TRUE)
ON CONFLICT (code) DO UPDATE SET
    display_name = EXCLUDED.display_name,
    weight = EXCLUDED.weight,
    sort_order = EXCLUDED.sort_order,
    is_active = EXCLUDED.is_active;

INSERT INTO public.rarities(name, sort_order, color_code, description)
VALUES
    ('Обычный', 1, '#9CA3AF', 'Обычная редкость'),
    ('Редкий', 2, '#38BDF8', 'Редкая редкость'),
    ('Эпический', 3, '#C084FC', 'Эпическая редкость'),
    ('Легендарный', 4, '#EAB308', 'Легендарная редкость')
ON CONFLICT (name) DO UPDATE SET
    sort_order = EXCLUDED.sort_order,
    color_code = EXCLUDED.color_code,
    description = EXCLUDED.description;

CREATE TABLE IF NOT EXISTS public.wheel_rarity_weights (
    code VARCHAR(20) PRIMARY KEY,
    display_name VARCHAR(40) NOT NULL,
    rarity_id BIGINT NOT NULL REFERENCES public.rarities(id) ON DELETE RESTRICT,
    weight INTEGER NOT NULL CHECK (weight >= 0),
    sort_order INTEGER NOT NULL
);

INSERT INTO public.wheel_rarity_weights(code, display_name, rarity_id, weight, sort_order)
SELECT v.code, v.display_name, r.id, v.weight, v.sort_order
FROM (VALUES
    ('COMMON', 'Обычная', 'Обычный', 40, 1),
    ('RARE', 'Редкая', 'Редкий', 30, 2),
    ('EPIC', 'Эпическая', 'Эпический', 20, 3),
    ('LEGENDARY', 'Легендарная', 'Легендарный', 10, 4)
) AS v(code, display_name, rarity_name, weight, sort_order)
JOIN public.rarities r ON r.name = v.rarity_name
ON CONFLICT (code) DO UPDATE SET
    display_name = EXCLUDED.display_name,
    rarity_id = EXCLUDED.rarity_id,
    weight = EXCLUDED.weight,
    sort_order = EXCLUDED.sort_order;

-- ---------------------------------------------------------------------------
-- 3. Seed every bonus variant the backend can award.
--    ×1.5: 1/2/3/3 days for common/rare/epic/legendary.
--    ×2:   1/1/2/3 days for common/rare/epic/legendary.
--    V6 restricts resource bonuses to 1..3 days, so no 4-day bonus is seeded.
--    Handle both supported DB layouts: duration_seconds + generated duration_days,
--    and the V6 layout with duration_days as a regular column.
-- ---------------------------------------------------------------------------
CREATE UNIQUE INDEX IF NOT EXISTS uq_bonuses_code
    ON public.bonuses(code);

DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'bonuses'
          AND column_name = 'duration_seconds'
    ) THEN
        EXECUTE $seed_seconds$
            INSERT INTO public.bonuses(
                code, name, description, bonus_type, effect_value,
                duration_seconds, is_active, image_url, rarity_id
            )
            SELECT v.code, v.name, v.description, v.bonus_type, v.effect_value,
                   v.duration_days * 86400, TRUE, v.image_url, r.id
            FROM (VALUES
                ('MULTIPLIER_15_1D', 'Множитель ×1,5', 'На 1 календарный день', 'resource', 1.5::numeric, 1, 'Обычный', 'assets/inventory/multiplier_15.png'),
                ('MULTIPLIER_15_2D', 'Множитель ×1,5', 'На 2 календарных дня', 'resource', 1.5::numeric, 2, 'Редкий', 'assets/inventory/multiplier_15.png'),
                ('MULTIPLIER_15_3D', 'Множитель ×1,5', 'На 3 календарных дня', 'resource', 1.5::numeric, 3, 'Эпический', 'assets/inventory/multiplier_15.png'),
                ('MULTIPLIER_15_3D_LEGENDARY', 'Множитель ×1,5', 'На 3 календарных дня · легендарный', 'resource', 1.5::numeric, 3, 'Легендарный', 'assets/inventory/multiplier_15.png'),
                ('MULTIPLIER_20_1D_COMMON', 'Множитель ×2', 'На 1 календарный день', 'resource', 2.0::numeric, 1, 'Обычный', 'assets/inventory/multiplier_20.png'),
                ('MULTIPLIER_20_1D', 'Множитель ×2', 'На 1 календарный день', 'resource', 2.0::numeric, 1, 'Редкий', 'assets/inventory/multiplier_20.png'),
                ('MULTIPLIER_20_2D', 'Множитель ×2', 'На 2 календарных дня', 'resource', 2.0::numeric, 2, 'Эпический', 'assets/inventory/multiplier_20.png'),
                ('MULTIPLIER_20_3D', 'Множитель ×2', 'На 3 календарных дня', 'resource', 2.0::numeric, 3, 'Легендарный', 'assets/inventory/multiplier_20.png'),
                ('STREAK_FREEZE', 'Заморозка серии', 'Защищает один пропущенный календарный день', 'freezing', 1.0::numeric, 1, 'Редкий', 'assets/inventory/streak_freeze.png')
            ) AS v(code, name, description, bonus_type, effect_value, duration_days, rarity_name, image_url)
            JOIN public.rarities r ON r.name = v.rarity_name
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
            INSERT INTO public.bonuses(
                code, name, description, bonus_type, effect_value,
                duration_days, is_active, image_url, rarity_id
            )
            SELECT v.code, v.name, v.description, v.bonus_type, v.effect_value,
                   v.duration_days, TRUE, v.image_url, r.id
            FROM (VALUES
                ('MULTIPLIER_15_1D', 'Множитель ×1,5', 'На 1 календарный день', 'resource', 1.5::numeric, 1, 'Обычный', 'assets/inventory/multiplier_15.png'),
                ('MULTIPLIER_15_2D', 'Множитель ×1,5', 'На 2 календарных дня', 'resource', 1.5::numeric, 2, 'Редкий', 'assets/inventory/multiplier_15.png'),
                ('MULTIPLIER_15_3D', 'Множитель ×1,5', 'На 3 календарных дня', 'resource', 1.5::numeric, 3, 'Эпический', 'assets/inventory/multiplier_15.png'),
                ('MULTIPLIER_15_3D_LEGENDARY', 'Множитель ×1,5', 'На 3 календарных дня · легендарный', 'resource', 1.5::numeric, 3, 'Легендарный', 'assets/inventory/multiplier_15.png'),
                ('MULTIPLIER_20_1D_COMMON', 'Множитель ×2', 'На 1 календарный день', 'resource', 2.0::numeric, 1, 'Обычный', 'assets/inventory/multiplier_20.png'),
                ('MULTIPLIER_20_1D', 'Множитель ×2', 'На 1 календарный день', 'resource', 2.0::numeric, 1, 'Редкий', 'assets/inventory/multiplier_20.png'),
                ('MULTIPLIER_20_2D', 'Множитель ×2', 'На 2 календарных дня', 'resource', 2.0::numeric, 2, 'Эпический', 'assets/inventory/multiplier_20.png'),
                ('MULTIPLIER_20_3D', 'Множитель ×2', 'На 3 календарных дня', 'resource', 2.0::numeric, 3, 'Легендарный', 'assets/inventory/multiplier_20.png'),
                ('STREAK_FREEZE', 'Заморозка серии', 'Защищает один пропущенный календарный день', 'freezing', 1.0::numeric, 1, 'Редкий', 'assets/inventory/streak_freeze.png')
            ) AS v(code, name, description, bonus_type, effect_value, duration_days, rarity_name, image_url)
            JOIN public.rarities r ON r.name = v.rarity_name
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

-- ---------------------------------------------------------------------------
-- 4. Wheel cosmetics. image_url values are Flutter asset paths, not web URLs.
-- ---------------------------------------------------------------------------
INSERT INTO public.items(code, name, description, item_type, rarity_id, image_url, is_active)
VALUES
    (
        'WHEEL_FRAME_EMERALD_VINE',
        'Изумрудная лоза',
        'Золотая рамка с изумрудными листьями и светящимися камнями.',
        'avatar_frame', NULL, 'assets/profile_frames/emerald_vine.png', TRUE
    ),
    (
        'WHEEL_BACKGROUND_MISTY_RUINS',
        'Затерянные руины',
        'Туманная лесная долина с древними руинами, водопадом и каменной тропой.',
        'profile_background', NULL, 'assets/profile_backgrounds/misty_ruins.png', TRUE
    ),
    (
        'TITLE_LUCKY',
        'Везунчик',
        'Титул для игрока, которому сопутствует удача.',
        'title', NULL, NULL, TRUE
    )
ON CONFLICT (code) WHERE code IS NOT NULL DO UPDATE SET
    name = EXCLUDED.name,
    description = EXCLUDED.description,
    item_type = EXCLUDED.item_type,
    image_url = EXCLUDED.image_url,
    is_active = TRUE;

CREATE TABLE IF NOT EXISTS public.user_profile_cosmetics (
    user_id BIGINT PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
    selected_avatar_frame_id BIGINT REFERENCES public.items(id) ON DELETE SET NULL,
    selected_profile_background_id BIGINT REFERENCES public.items(id) ON DELETE SET NULL,
    selected_title_id BIGINT REFERENCES public.items(id) ON DELETE SET NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ---------------------------------------------------------------------------
-- 5. Persist all spin outcomes and make operationId the idempotency boundary.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.wheel_spins (
    id BIGINT GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    wheel_id BIGINT REFERENCES public.wheels(id) ON DELETE RESTRICT,
    wheel_reward_id BIGINT,
    operation_id UUID,
    cost_paid BIGINT NOT NULL CHECK (cost_paid >= 0),
    spin_status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (spin_status IN ('pending', 'completed', 'failed', 'cancelled')),
    category_code VARCHAR(40),
    category_name VARCHAR(100),
    category_weight INTEGER,
    rarity_code VARCHAR(20),
    rarity_name VARCHAR(40),
    rarity_weight INTEGER,
    reward_code VARCHAR(80),
    reward_name VARCHAR(150),
    reward_type VARCHAR(30),
    reward_amount BIGINT,
    modifier_hundredths INTEGER,
    duration_days INTEGER,
    bonus_id BIGINT REFERENCES public.bonuses(id) ON DELETE RESTRICT,
    item_id BIGINT REFERENCES public.items(id) ON DELETE RESTRICT,
    duplicate_converted BOOLEAN NOT NULL DEFAULT FALSE,
    duplicate_compensation BIGINT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS wheel_id BIGINT
    REFERENCES public.wheels(id) ON DELETE RESTRICT;
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS operation_id UUID;
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS category_code VARCHAR(40);
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS category_name VARCHAR(100);
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS category_weight INTEGER;
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS rarity_code VARCHAR(20);
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS rarity_name VARCHAR(40);
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS rarity_weight INTEGER;
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS reward_code VARCHAR(80);
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS reward_name VARCHAR(150);
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS reward_type VARCHAR(30);
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS reward_amount BIGINT;
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS modifier_hundredths INTEGER;
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS duration_days INTEGER;
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS bonus_id BIGINT
    REFERENCES public.bonuses(id) ON DELETE RESTRICT;
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS item_id BIGINT
    REFERENCES public.items(id) ON DELETE RESTRICT;
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS duplicate_converted BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE public.wheel_spins ADD COLUMN IF NOT EXISTS duplicate_compensation BIGINT;

-- The legacy schema required wheel_reward_id for completed spins. The new
-- server-authored reward types are stored directly in wheel_spins instead.
DO $$
DECLARE
    constraint_name TEXT;
BEGIN
    FOR constraint_name IN
        SELECT c.conname
        FROM pg_constraint c
        JOIN pg_class t ON t.oid = c.conrelid
        JOIN pg_namespace n ON n.oid = t.relnamespace
        WHERE n.nspname = 'public'
          AND t.relname = 'wheel_spins'
          AND c.contype = 'c'
          AND pg_get_constraintdef(c.oid) ILIKE '%wheel_reward_id%'
          AND pg_get_constraintdef(c.oid) ILIKE '%spin_status%'
    LOOP
        EXECUTE format('ALTER TABLE public.wheel_spins DROP CONSTRAINT %I', constraint_name);
    END LOOP;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_wheel_spins_user_operation
    ON public.wheel_spins(user_id, operation_id) WHERE operation_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_wheel_spins_user_created_v12
    ON public.wheel_spins(user_id, created_at DESC, id DESC);
COMMIT;
