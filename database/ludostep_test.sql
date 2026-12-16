\set ON_ERROR_STOP on
\encoding UTF8
-- =========================================
-- LudoStep: тестовая схема базы данных PostgreSQL
-- =========================================

-- ВНИМАНИЕ:
-- Скрипт удаляет существующую базу данных ludostep_test
-- вместе со всеми хранящимися в ней данными.

DROP DATABASE IF EXISTS ludostep_test WITH (FORCE);
CREATE DATABASE ludostep_test WITH ENCODING = 'UTF8' TEMPLATE = template0;
\connect ludostep_test

BEGIN;

-- =========================================
-- Создание таблиц
-- =========================================

-- Пользователи приложения и данные для авторизации
CREATE TABLE users (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username VARCHAR(50) NOT NULL UNIQUE,
    display_name VARCHAR(50),
    avatar_storage_key VARCHAR(255),
    password_hash TEXT NOT NULL,
    birth_date DATE,
    gender VARCHAR(20) CHECK (gender IN ('Мужской', 'Женский')),
    email VARCHAR(254) NOT NULL UNIQUE,
    height_cm NUMERIC(5,2) CHECK (height_cm > 0),
    weight_kg NUMERIC(5,2) CHECK (weight_kg > 0),
    date_registration TIMESTAMPTZ NOT NULL
       DEFAULT CURRENT_TIMESTAMP,
    date_last_login TIMESTAMPTZ
);

CREATE UNIQUE INDEX ux_users_username_ci ON users (LOWER(username));

-- Баланс ресурсов пользователя и статистика их получения и расходования
CREATE TABLE resources (
    user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    amount BIGINT NOT NULL DEFAULT 0,
    earn_total BIGINT NOT NULL DEFAULT 0,
    spent_total BIGINT NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (amount >= 0 AND earn_total >= 0 AND spent_total >= 0)
);

-- Персональные настройки пользователя
CREATE TABLE settings (
    user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    language VARCHAR(10) NOT NULL DEFAULT 'ru',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    notifications_enabled BOOLEAN NOT NULL DEFAULT TRUE
);

-- Ежедневная статистика количества пройденных пользователем шагов
CREATE TABLE daily_steps (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    step_date DATE NOT NULL,
    step_count INTEGER NOT NULL CHECK (step_count >= 0),
    synced_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (user_id, step_date)
);

-- История операций по начислению, расходованию и корректировке ресурсов
CREATE TABLE resource_transactions (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    amount BIGINT NOT NULL CHECK (amount > 0),
    transaction_type VARCHAR(20) NOT NULL
        CHECK (transaction_type IN ('earn', 'spend', 'refund', 'adjustment')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Маршруты приложения с указанием типа и общей протяжённости
CREATE TABLE routes (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    description TEXT,
    route_type VARCHAR(30) NOT NULL
    CHECK (route_type IN ('main', 'secondary')),
    total_distance NUMERIC(12,3) NOT NULL CHECK (total_distance > 0),
    cover_image_url TEXT
);

-- Контрольные точки, составляющие маршруты
CREATE TABLE route_points (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    route_id BIGINT NOT NULL REFERENCES routes(id) ON DELETE CASCADE,
    name VARCHAR(150) NOT NULL,
    description TEXT,
    point_order INTEGER NOT NULL CHECK (point_order > 0),
    distance_from_start NUMERIC(12,3) NOT NULL CHECK (distance_from_start >= 0),
    point_type VARCHAR(30) NOT NULL,
    UNIQUE (route_id, point_order)
);

-- Маршруты пользователей и информация об их прохождении
CREATE TABLE user_routes (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    route_id BIGINT NOT NULL REFERENCES routes(id) ON DELETE RESTRICT,
    progress_distance NUMERIC(12,3) NOT NULL DEFAULT 0 CHECK (progress_distance >= 0),
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    unlocked_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status VARCHAR(20) NOT NULL DEFAULT 'unlocked'
        CHECK (status IN ('unlocked', 'in_progress', 'completed')),
    UNIQUE (user_id, route_id)
);

-- Игровые места с описанием, изображением и адресом
CREATE TABLE places (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    description TEXT,
    image_url TEXT,
    place_type VARCHAR(30) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    address TEXT
);

-- Связь пользователей с открытыми ими игровыми местами
CREATE TABLE unlocked_places (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    place_id BIGINT NOT NULL REFERENCES places(id) ON DELETE RESTRICT,
    unlocked_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, place_id)
);

-- Каталог игровых бонусов и параметры их действия
CREATE TABLE bonuses (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(120) NOT NULL,
    description TEXT,
    bonus_type VARCHAR(30) NOT NULL
        CHECK (bonus_type IN ('resource', 'freezing')),
    effect_value NUMERIC(12,4) NOT NULL,
    duration_seconds INTEGER NOT NULL CHECK (duration_seconds > 0),
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- Бонусы пользователей, их количество и состояние активации
CREATE TABLE user_bonuses (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    bonuses_id BIGINT NOT NULL REFERENCES bonuses(id) ON DELETE RESTRICT,
    activated_at TIMESTAMPTZ,
    expires_at TIMESTAMPTZ,
    is_active BOOLEAN NOT NULL DEFAULT FALSE,
    quantity INTEGER NOT NULL DEFAULT 0 CHECK (quantity >= 0),
    PRIMARY KEY (user_id, bonuses_id),
    CHECK (expires_at IS NULL OR activated_at IS NULL OR expires_at >= activated_at)
);

-- Каталог уровней редкости игровых предметов
CREATE TABLE rarities (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(50) NOT NULL UNIQUE,
    sort_order INTEGER NOT NULL,
    color_code VARCHAR(20) NOT NULL,
    description TEXT
);

-- Каталог игровых предметов с указанием типа и редкости
CREATE TABLE items (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(120) NOT NULL,
    description TEXT,
    item_type VARCHAR(30) NOT NULL
     CHECK (item_type IN ('avatar')),
    rarity_id BIGINT REFERENCES rarities(id) ON DELETE RESTRICT,
    image_url TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- Инвентарь пользователей с количеством и состоянием предметов
CREATE TABLE user_inventory (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    item_id BIGINT NOT NULL REFERENCES items(id) ON DELETE RESTRICT,
    quantity INTEGER NOT NULL DEFAULT 1 CHECK (quantity > 0),
    is_active BOOLEAN NOT NULL DEFAULT FALSE,
    obtained_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (user_id, item_id)
);

-- Каталог наград с привязкой к бонусам, маршрутам, местам, предметам или ресурсам
-- Целевые внешние ключи, допускающие значение null, являются альтернативами, выбранными параметром reward_type.
CREATE TABLE reward_catalog (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    description TEXT,
    reward_type VARCHAR(20) NOT NULL
        CHECK (reward_type IN ('bonus', 'route', 'place', 'item', 'resource')),
    bonuses_id BIGINT REFERENCES bonuses(id) ON DELETE RESTRICT,
    route_id BIGINT REFERENCES routes(id) ON DELETE RESTRICT,
    place_id BIGINT REFERENCES places(id) ON DELETE RESTRICT,
    item_id BIGINT REFERENCES items(id) ON DELETE RESTRICT,
    resource_amount BIGINT,
    CHECK (
        (reward_type = 'bonus' AND bonuses_id IS NOT NULL AND route_id IS NULL AND place_id IS NULL AND item_id IS NULL AND resource_amount IS NULL) OR
        (reward_type = 'route' AND bonuses_id IS NULL AND route_id IS NOT NULL AND place_id IS NULL AND item_id IS NULL AND resource_amount IS NULL) OR
        (reward_type = 'place' AND bonuses_id IS NULL AND route_id IS NULL AND place_id IS NOT NULL AND item_id IS NULL AND resource_amount IS NULL) OR
        (reward_type = 'item' AND bonuses_id IS NULL AND route_id IS NULL AND place_id IS NULL AND item_id IS NOT NULL AND resource_amount IS NULL) OR
        (reward_type = 'resource' AND bonuses_id IS NULL AND route_id IS NULL AND place_id IS NULL AND item_id IS NULL AND resource_amount IS NOT NULL AND resource_amount > 0)
    )
);

-- Игровые колёса приключений и стоимость одной прокрутки
CREATE TABLE wheels (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(120) NOT NULL,
    description TEXT,
    spin_cost BIGINT NOT NULL CHECK (spin_cost >= 0),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Награды колёс с весами выпадения и правилами обработки повторов
CREATE TABLE wheel_rewards (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    wheel_id BIGINT NOT NULL REFERENCES wheels(id) ON DELETE CASCADE,
    weight NUMERIC(12,4) NOT NULL CHECK (weight > 0),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    reward_id BIGINT NOT NULL REFERENCES reward_catalog(id) ON DELETE RESTRICT,
    duplicate_policy VARCHAR(20) NOT NULL DEFAULT 'allow'
        CHECK (duplicate_policy IN ('allow', 'deny', 'convert')),
    UNIQUE (wheel_id, reward_id)
);

-- История прокруток колёс пользователями и результаты операций
CREATE TABLE wheel_spins (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    wheel_reward_id BIGINT REFERENCES wheel_rewards(id) ON DELETE RESTRICT,
    cost_paid BIGINT NOT NULL CHECK (cost_paid >= 0),
    spin_status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (spin_status IN ('pending', 'completed', 'failed', 'cancelled')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (spin_status <> 'completed'
        OR wheel_reward_id IS NOT NULL)
);

-- Каталог достижений с условиями получения и возможными наградами
CREATE TABLE achievements (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    description TEXT,
    icon_url TEXT,
    achievement_type VARCHAR(30) NOT NULL,
    target_value NUMERIC(14,3) NOT NULL CHECK (target_value > 0),
    reward_id BIGINT REFERENCES reward_catalog(id) ON DELETE RESTRICT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- Прогресс пользователей по достижениям и информация об их получении
CREATE TABLE user_achievements (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    achievement_id BIGINT NOT NULL REFERENCES achievements(id) ON DELETE RESTRICT,
    unlocked_at TIMESTAMPTZ,
    current_value NUMERIC(14,3) NOT NULL DEFAULT 0 CHECK (current_value >= 0),
    reward_claimed_at TIMESTAMPTZ,
    PRIMARY KEY (user_id, achievement_id)
);

-- Каталог заданий с условиями выполнения, сроками действия и наградами
CREATE TABLE quests (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    description TEXT,
    quest_type VARCHAR(30) NOT NULL,
    target_value NUMERIC(14,3) NOT NULL CHECK (target_value > 0),
    reward_id BIGINT REFERENCES reward_catalog(id) ON DELETE RESTRICT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    valid_from TIMESTAMPTZ,
    valid_until TIMESTAMPTZ,
    CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from)
);

-- Задания пользователей, их текущий прогресс и статус выполнения
CREATE TABLE user_quests (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    quest_id BIGINT NOT NULL REFERENCES quests(id) ON DELETE RESTRICT,
    current_value NUMERIC(14,3) NOT NULL DEFAULT 0 CHECK (current_value >= 0),
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active', 'completed', 'claimed', 'expired')),
    started_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    completed_at TIMESTAMPTZ,
    claimed_at TIMESTAMPTZ,
    UNIQUE (user_id, quest_id)
);

-- =========================================
-- Создание индексов
-- =========================================

-- История операций с ресурсами пользователя
CREATE INDEX IF NOT EXISTS idx_resource_transactions_user_created
    ON resource_transactions (user_id, created_at DESC);

-- История прокруток колеса пользователя
CREATE INDEX IF NOT EXISTS idx_wheel_spins_user_created
    ON wheel_spins (user_id, created_at DESC);

-- Поиск прокруток по выпавшей награде
CREATE INDEX IF NOT EXISTS idx_wheel_spins_wheel_reward
    ON wheel_spins (wheel_reward_id);

-- Поиск пользователей, открывших определённый маршрут
CREATE INDEX IF NOT EXISTS idx_user_routes_route
    ON user_routes (route_id);

-- Поиск пользователей, открывших определённое место
CREATE INDEX IF NOT EXISTS idx_unlocked_places_place
    ON unlocked_places (place_id);

-- Поиск пользователей, имеющих определённый бонус
CREATE INDEX IF NOT EXISTS idx_user_bonuses_bonus
    ON user_bonuses (bonuses_id);

-- Поиск пользователей, имеющих определённый предмет
CREATE INDEX IF NOT EXISTS idx_user_inventory_item
    ON user_inventory (item_id);

-- Поиск колёс, в которых используется определённая награда
CREATE INDEX IF NOT EXISTS idx_wheel_rewards_reward
    ON wheel_rewards (reward_id);

-- Поиск пользователей, получивших определённое достижение
CREATE INDEX IF NOT EXISTS idx_user_achievements_achievement
    ON user_achievements (achievement_id);

-- Поиск пользователей, которым назначено определённое задание
CREATE INDEX IF NOT EXISTS idx_user_quests_quest
    ON user_quests (quest_id);

-- Поиск наград по соответствующим объектам
CREATE INDEX IF NOT EXISTS idx_reward_catalog_bonus
    ON reward_catalog (bonuses_id);

CREATE INDEX IF NOT EXISTS idx_reward_catalog_route
    ON reward_catalog (route_id);

CREATE INDEX IF NOT EXISTS idx_reward_catalog_place
    ON reward_catalog (place_id);

CREATE INDEX IF NOT EXISTS idx_reward_catalog_item
    ON reward_catalog (item_id);

-- Поиск достижений по связанной награде
CREATE INDEX IF NOT EXISTS idx_achievements_reward
    ON achievements (reward_id);

-- Поиск заданий по связанной награде
CREATE INDEX IF NOT EXISTS idx_quests_reward
    ON quests (reward_id);

-- =========================================
-- Создание триггеров
-- =========================================

-- Автоматическое обновление времени изменения записи

CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Обновление времени изменения баланса пользователя

CREATE TRIGGER trg_resources_updated_at
    BEFORE UPDATE ON resources
    FOR EACH ROW
    EXECUTE FUNCTION set_updated_at();

-- Обновление времени изменения настроек пользователя

CREATE TRIGGER trg_settings_updated_at
    BEFORE UPDATE ON settings
    FOR EACH ROW
    EXECUTE FUNCTION set_updated_at();

COMMIT;

-- ===== V2__account_profile_fields.sql =====
-- Safe, forward-only migration for editable account profile and avatar storage.
-- Execute once against the existing ludostep database. Do NOT run ludostep.sql.

ALTER TABLE public.users
    ADD COLUMN IF NOT EXISTS display_name VARCHAR(50);

UPDATE public.users
SET display_name = username
WHERE display_name IS NULL;

ALTER TABLE public.users
    ALTER COLUMN display_name SET NOT NULL;

ALTER TABLE public.users
    ADD COLUMN IF NOT EXISTS avatar_storage_key VARCHAR(255);


-- ===== V3__remove_user_login_name.sql =====
BEGIN;
ALTER TABLE public.users DROP COLUMN IF EXISTS username;
COMMIT;


-- ===== V4__required_unique_username_optional_display_name.sql =====
-- Restore the required unique login field and make display_name optional.
-- Safe forward-only migration for an existing database. Run once against
-- ludostep after stopping the backend. Do not recreate the database.

BEGIN;

ALTER TABLE public.users
    ADD COLUMN IF NOT EXISTS username VARCHAR(50);

ALTER TABLE public.users
    ADD COLUMN IF NOT EXISTS display_name VARCHAR(50);

-- Preserve existing usernames. For rows where an older migration removed
-- username, recover it from display_name when possible. If it is blank or
-- conflicts with another username, use a unique generated login.
DO $$
DECLARE
    user_row RECORD;
    candidate TEXT;
    fallback_counter INTEGER;
BEGIN
    FOR user_row IN
        SELECT id, username, display_name
        FROM public.users
        ORDER BY id
    LOOP
        candidate := NULLIF(BTRIM(user_row.username), '');

        IF candidate IS NULL OR EXISTS (
            SELECT 1
            FROM public.users other_user
            WHERE other_user.id <> user_row.id
              AND other_user.username = candidate
        ) THEN
            candidate := LEFT(COALESCE(NULLIF(BTRIM(user_row.display_name), ''), 'player'), 50);

            IF EXISTS (
                SELECT 1
                FROM public.users other_user
                WHERE other_user.id <> user_row.id
                  AND other_user.username = candidate
            ) THEN
                fallback_counter := 0;
                candidate := 'user_' || user_row.id::TEXT;
                WHILE EXISTS (
                    SELECT 1
                    FROM public.users other_user
                    WHERE other_user.id <> user_row.id
                      AND other_user.username = candidate
                ) LOOP
                    fallback_counter := fallback_counter + 1;
                    candidate := 'user_' || user_row.id::TEXT || '_' || fallback_counter::TEXT;
                END LOOP;
            END IF;
        END IF;

        UPDATE public.users
        SET username = candidate
        WHERE id = user_row.id;
    END LOOP;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS ux_users_username
    ON public.users (username);

ALTER TABLE public.users
    ALTER COLUMN username SET NOT NULL;

ALTER TABLE public.users
    ALTER COLUMN display_name DROP NOT NULL;

COMMIT;


-- ===== V4__resource_accruals.sql =====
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


-- ===== V5__resource_snapshots_and_debits.sql =====
BEGIN;
-- Monotonic per-account version for coherent mobile resource snapshots.
ALTER TABLE resources ADD COLUMN resource_version BIGINT NOT NULL DEFAULT 0
    CHECK (resource_version >= 0);
-- An internal game operation may debit its cost at most once.
ALTER TABLE resource_transactions ADD COLUMN operation_id UUID;
CREATE UNIQUE INDEX uq_resource_transactions_operation
    ON resource_transactions (user_id, operation_id) WHERE operation_id IS NOT NULL;
COMMIT;


-- ===== V6__bonus_inventory.sql =====
\encoding UTF8

BEGIN;

-- PostgreSQL's standard extension supplies equality for bigint in a GiST constraint.
CREATE EXTENSION IF NOT EXISTS btree_gist;

-- Do not silently discard legacy assignments or reinterpret unknown bonuses.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM user_bonuses
               WHERE activated_at IS NOT NULL OR expires_at IS NOT NULL OR is_active) THEN
        RAISE EXCEPTION 'V6: legacy bonus assignments require explicit migration';
    END IF;
    IF EXISTS (SELECT 1 FROM bonuses WHERE NOT (
        (bonus_type = 'resource' AND effect_value IN (1.5, 2)
            AND duration_seconds IN (86400, 172800, 259200)) OR
        (bonus_type = 'freezing' AND effect_value = 1 AND duration_seconds = 86400))) THEN
        RAISE EXCEPTION 'V6: unsupported legacy bonus definition';
    END IF;
END $$;

INSERT INTO rarities(name, sort_order, color_code, description) VALUES
    ('Обычный', 1, '#9CA3AF', 'Обычная редкость'),
    ('Редкий', 2, '#38BDF8', 'Редкая редкость'),
    ('Эпический', 3, '#C084FC', 'Эпическая редкость'),
    ('Легендарный', 4, '#EAB308', 'Легендарная редкость')
ON CONFLICT (name) DO NOTHING;

ALTER TABLE bonuses ADD COLUMN code VARCHAR(40),
    ADD COLUMN duration_days INTEGER,
    ADD COLUMN rarity_id BIGINT REFERENCES rarities(id) ON DELETE RESTRICT,
    ADD COLUMN image_url TEXT;

UPDATE bonuses SET duration_days = duration_seconds / 86400,
    code = CASE WHEN bonus_type = 'freezing' THEN 'STREAK_FREEZE'
        ELSE 'MULTIPLIER_' || CASE WHEN effect_value = 1.5 THEN '15' ELSE '20' END
             || '_' || (duration_seconds / 86400)::text || 'D' END;

-- Duplicate legacy codes abort the transaction instead of merging inventories.
ALTER TABLE bonuses ALTER COLUMN code SET NOT NULL, ADD CONSTRAINT uq_bonuses_code UNIQUE(code);

WITH catalog(code, name, description, bonus_type, effect_value, duration_days, rarity, image_url) AS (VALUES
    ('MULTIPLIER_15_1D', 'Множитель ×1,5', 'На 1 календарный день', 'resource', 1.5, 1, 'Обычный', 'assets/inventory/multiplier_15.png'),
    ('MULTIPLIER_15_2D', 'Множитель ×1,5', 'На 2 календарных дня', 'resource', 1.5, 2, 'Редкий', 'assets/inventory/multiplier_15.png'),
    ('MULTIPLIER_15_3D', 'Множитель ×1,5', 'На 3 календарных дня', 'resource', 1.5, 3, 'Эпический', 'assets/inventory/multiplier_15.png'),
    ('MULTIPLIER_20_1D', 'Множитель ×2', 'На 1 календарный день', 'resource', 2, 1, 'Редкий', 'assets/inventory/multiplier_20.png'),
    ('MULTIPLIER_20_2D', 'Множитель ×2', 'На 2 календарных дня', 'resource', 2, 2, 'Эпический', 'assets/inventory/multiplier_20.png'),
    ('MULTIPLIER_20_3D', 'Множитель ×2', 'На 3 календарных дня', 'resource', 2, 3, 'Легендарный', 'assets/inventory/multiplier_20.png'),
    ('STREAK_FREEZE', 'Заморозка серии', 'Защищает один пропущенный календарный день', 'freezing', 1, 1, 'Редкий', 'assets/inventory/streak_freeze.png')
)
INSERT INTO bonuses(code, name, description, bonus_type, effect_value, duration_days, duration_seconds, rarity_id, image_url)
SELECT c.code, c.name, c.description, c.bonus_type, c.effect_value, c.duration_days,
       c.duration_days * 86400, r.id, c.image_url
FROM catalog c JOIN rarities r ON r.name = c.rarity
ON CONFLICT (code) DO UPDATE SET name=EXCLUDED.name, description=EXCLUDED.description,
    rarity_id=EXCLUDED.rarity_id, image_url=EXCLUDED.image_url, is_active=TRUE;

ALTER TABLE bonuses DROP COLUMN duration_seconds,
    ALTER COLUMN duration_days SET NOT NULL,
    ALTER COLUMN rarity_id SET NOT NULL,
    ALTER COLUMN image_url SET NOT NULL,
    ADD CONSTRAINT ck_bonus_effect_duration CHECK (
        (bonus_type = 'resource' AND effect_value IN (1.5, 2) AND duration_days BETWEEN 1 AND 3)
        OR (bonus_type = 'freezing' AND effect_value = 1 AND duration_days = 1));
ALTER TABLE user_bonuses DROP COLUMN activated_at, DROP COLUMN expires_at, DROP COLUMN is_active;

CREATE TABLE bonus_activations (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    bonus_id BIGINT NOT NULL REFERENCES bonuses(id) ON DELETE RESTRICT,
    operation_id UUID NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE NOT NULL,
    multiplier NUMERIC(4,2) NOT NULL CHECK (multiplier IN (1.5, 2)),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (end_date - start_date BETWEEN 0 AND 2),
    UNIQUE (user_id, operation_id),
    CONSTRAINT ex_bonus_activation_overlap EXCLUDE USING gist
        (user_id WITH =, daterange(start_date, end_date, '[]') WITH &&)
);
CREATE INDEX idx_bonus_activations_bonus ON bonus_activations(bonus_id);
CREATE INDEX idx_bonus_activations_user_dates ON bonus_activations(user_id, start_date, end_date);

COMMIT;


-- ===== V7__fix_bonus_catalog_encoding.sql =====
-- Repair the seven V6 catalog entries if UTF-8 was imported as WIN1251.
-- ASCII-only source; U& literals make the repair independent of console encoding.
-- Safe to run again after a successful repair. Run with the backend stopped.
BEGIN;

LOCK TABLE rarities, bonuses, items IN SHARE ROW EXCLUSIVE MODE;

DO $$
DECLARE
    r record;
    correct_id bigint;
    corrupt_id bigint;
BEGIN
    IF current_setting('server_encoding') <> 'UTF8' THEN
        RAISE EXCEPTION 'V7 requires a UTF8 database';
    END IF;
    IF (SELECT count(*) FROM bonuses WHERE code IN ('MULTIPLIER_15_1D', 'MULTIPLIER_15_2D', 'MULTIPLIER_15_3D', 'MULTIPLIER_20_1D', 'MULTIPLIER_20_2D', 'MULTIPLIER_20_3D', 'STREAK_FREEZE')) <> 7 THEN
        RAISE EXCEPTION 'V7 requires all seven V6 bonus catalog entries';
    END IF;

    FOR r IN SELECT * FROM (VALUES
        (U&'\041E\0431\044B\0447\043D\044B\0439', U&'\0420\045B\0420\00B1\0421\2039\0421\2021\0420\0405\0421\2039\0420\2116', U&'\041E\0431\044B\0447\043D\0430\044F \0440\0435\0434\043A\043E\0441\0442\044C', U&'\0420\045B\0420\00B1\0421\2039\0421\2021\0420\0405\0420\00B0\0421\040F \0421\0402\0420\00B5\0420\0491\0420\0454\0420\0455\0421\0403\0421\201A\0421\040A'),
        (U&'\0420\0435\0434\043A\0438\0439', U&'\0420\00A0\0420\00B5\0420\0491\0420\0454\0420\0451\0420\2116', U&'\0420\0435\0434\043A\0430\044F \0440\0435\0434\043A\043E\0441\0442\044C', U&'\0420\00A0\0420\00B5\0420\0491\0420\0454\0420\00B0\0421\040F \0421\0402\0420\00B5\0420\0491\0420\0454\0420\0455\0421\0403\0421\201A\0421\040A'),
        (U&'\042D\043F\0438\0447\0435\0441\043A\0438\0439', U&'\0420\00AD\0420\0457\0420\0451\0421\2021\0420\00B5\0421\0403\0420\0454\0420\0451\0420\2116', U&'\042D\043F\0438\0447\0435\0441\043A\0430\044F \0440\0435\0434\043A\043E\0441\0442\044C', U&'\0420\00AD\0420\0457\0420\0451\0421\2021\0420\00B5\0421\0403\0420\0454\0420\00B0\0421\040F \0421\0402\0420\00B5\0420\0491\0420\0454\0420\0455\0421\0403\0421\201A\0421\040A'),
        (U&'\041B\0435\0433\0435\043D\0434\0430\0440\043D\044B\0439', U&'\0420\203A\0420\00B5\0420\0456\0420\00B5\0420\0405\0420\0491\0420\00B0\0421\0402\0420\0405\0421\2039\0420\2116', U&'\041B\0435\0433\0435\043D\0434\0430\0440\043D\0430\044F \0440\0435\0434\043A\043E\0441\0442\044C', U&'\0420\203A\0420\00B5\0420\0456\0420\00B5\0420\0405\0420\0491\0420\00B0\0421\0402\0420\0405\0420\00B0\0421\040F \0421\0402\0420\00B5\0420\0491\0420\0454\0420\0455\0421\0403\0421\201A\0421\040A')
    ) AS expected(correct_name, corrupt_name, correct_description, corrupt_description)
    LOOP
        SELECT id INTO correct_id FROM rarities WHERE name = r.correct_name;
        SELECT id INTO corrupt_id FROM rarities WHERE name = r.corrupt_name;

        IF correct_id IS NULL AND corrupt_id IS NULL THEN
            RAISE EXCEPTION 'V7: expected rarity not found: %', r.correct_name;
        ELSIF correct_id IS NULL THEN
            -- Keep the original rarity id and all foreign keys.
            UPDATE rarities SET name = r.correct_name WHERE id = corrupt_id;
            correct_id := corrupt_id;
        ELSIF corrupt_id IS NOT NULL THEN
            -- The correct rarity already exists. Merge only the exact V6 duplicate.
            UPDATE bonuses SET rarity_id = correct_id WHERE rarity_id = corrupt_id;
            UPDATE items SET rarity_id = correct_id WHERE rarity_id = corrupt_id;
            DELETE FROM rarities WHERE id = corrupt_id;
        END IF;

        -- Do not overwrite unrelated/custom descriptions.
        UPDATE rarities SET description = r.correct_description
        WHERE id = correct_id AND description = r.corrupt_description;
    END LOOP;
END $$;

-- Stable ASCII codes identify the catalog; do not touch ids, quantities or effects.
UPDATE bonuses AS b SET name = v.name, description = v.description
FROM (VALUES
    ('MULTIPLIER_15_1D', U&'\041C\043D\043E\0436\0438\0442\0435\043B\044C \00D71,5', U&'\041D\0430 1 \043A\0430\043B\0435\043D\0434\0430\0440\043D\044B\0439 \0434\0435\043D\044C'),
    ('MULTIPLIER_15_2D', U&'\041C\043D\043E\0436\0438\0442\0435\043B\044C \00D71,5', U&'\041D\0430 2 \043A\0430\043B\0435\043D\0434\0430\0440\043D\044B\0445 \0434\043D\044F'),
    ('MULTIPLIER_15_3D', U&'\041C\043D\043E\0436\0438\0442\0435\043B\044C \00D71,5', U&'\041D\0430 3 \043A\0430\043B\0435\043D\0434\0430\0440\043D\044B\0445 \0434\043D\044F'),
    ('MULTIPLIER_20_1D', U&'\041C\043D\043E\0436\0438\0442\0435\043B\044C \00D72', U&'\041D\0430 1 \043A\0430\043B\0435\043D\0434\0430\0440\043D\044B\0439 \0434\0435\043D\044C'),
    ('MULTIPLIER_20_2D', U&'\041C\043D\043E\0436\0438\0442\0435\043B\044C \00D72', U&'\041D\0430 2 \043A\0430\043B\0435\043D\0434\0430\0440\043D\044B\0445 \0434\043D\044F'),
    ('MULTIPLIER_20_3D', U&'\041C\043D\043E\0436\0438\0442\0435\043B\044C \00D72', U&'\041D\0430 3 \043A\0430\043B\0435\043D\0434\0430\0440\043D\044B\0445 \0434\043D\044F'),
    ('STREAK_FREEZE', U&'\0417\0430\043C\043E\0440\043E\0437\043A\0430 \0441\0435\0440\0438\0438', U&'\0417\0430\0449\0438\0449\0430\0435\0442 \043E\0434\0438\043D \043F\0440\043E\043F\0443\0449\0435\043D\043D\044B\0439 \043A\0430\043B\0435\043D\0434\0430\0440\043D\044B\0439 \0434\0435\043D\044C')
) AS v(code, name, description)
WHERE b.code = v.code
  AND (b.name IS DISTINCT FROM v.name OR b.description IS DISTINCT FROM v.description);

COMMIT;


-- ===== V8__developer_adjustments.sql =====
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


-- ===== V9__restore_email_only_accounts.sql =====
-- Restore email-only login and non-unique display names after the conflicting V4 migration.
-- Run against an existing database; no database or user is recreated.
BEGIN;
ALTER TABLE public.users ADD COLUMN IF NOT EXISTS display_name VARCHAR(50);
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'users' AND column_name = 'username') THEN
        EXECUTE $sql$
            UPDATE public.users SET display_name = LEFT(BTRIM(username), 50)
            WHERE (display_name IS NULL OR BTRIM(display_name) = '')
              AND username IS NOT NULL AND BTRIM(username) <> ''
        $sql$;
    END IF;
END $$;
UPDATE public.users SET display_name = 'Player ' || id::text
WHERE display_name IS NULL OR BTRIM(display_name) = '';
ALTER TABLE public.users ALTER COLUMN display_name SET NOT NULL;
ALTER TABLE public.users DROP COLUMN IF EXISTS username;
COMMIT;


-- ===== V10__task_reward_claims.sql =====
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


-- ===== V11__daily_streaks.sql =====
\encoding UTF8

BEGIN;

-- Server-authoritative daily streak state. The first request for an existing
-- account starts tracking from the preceding game day; old history is not
-- silently converted into streak progress.
CREATE TABLE IF NOT EXISTS user_streaks (
    user_id BIGINT PRIMARY KEY
        REFERENCES users(id) ON DELETE CASCADE,

    current_streak INTEGER NOT NULL DEFAULT 0
        CHECK (current_streak >= 0),
    longest_streak INTEGER NOT NULL DEFAULT 0
        CHECK (longest_streak >= current_streak),
    last_processed_date DATE NOT NULL,

    -- Kept pending until the player chooses to spend freezes or start over.
    pending_missed_days INTEGER NOT NULL DEFAULT 0
        CHECK (pending_missed_days >= 0),
    pending_completed_days INTEGER NOT NULL DEFAULT 0
        CHECK (pending_completed_days >= 0),
    pending_trailing_streak INTEGER NOT NULL DEFAULT 0
        CHECK (pending_trailing_streak >= 0),
    pending_through_date DATE,

    -- Insufficient-freezes notice is acknowledged only after it is shown.
    reset_notice_pending BOOLEAN NOT NULL DEFAULT FALSE,
    reset_notice_streak INTEGER,
    reset_notice_missed_days INTEGER,
    reset_notice_freezes_available INTEGER,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT ck_user_streak_pending_gap CHECK (
        (pending_missed_days = 0
            AND pending_completed_days = 0
            AND pending_trailing_streak = 0
            AND pending_through_date IS NULL)
        OR
        (pending_missed_days > 0
            AND pending_through_date IS NOT NULL)
    ),
    CONSTRAINT ck_user_streak_reset_notice CHECK (
        (reset_notice_pending
            AND reset_notice_streak IS NOT NULL
            AND reset_notice_streak >= 0
            AND reset_notice_missed_days IS NOT NULL
            AND reset_notice_missed_days > 0
            AND reset_notice_freezes_available IS NOT NULL
            AND reset_notice_freezes_available >= 0)
        OR
        (NOT reset_notice_pending
            AND reset_notice_streak IS NULL
            AND reset_notice_missed_days IS NULL
            AND reset_notice_freezes_available IS NULL)
    )
);

COMMIT;


-- ===== V12__wheel_backend.sql =====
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


-- ===== V13__achievements.sql =====
\encoding UTF8
BEGIN;

-- Keep legacy rows and IDs. Only the coded catalog is exposed by the new API.
ALTER TABLE achievements ADD COLUMN IF NOT EXISTS code VARCHAR(64);
ALTER TABLE achievements ADD COLUMN IF NOT EXISTS tier VARCHAR(16)
    CHECK (tier IN ('BRONZE', 'SILVER', 'GOLD'));
CREATE UNIQUE INDEX IF NOT EXISTS uq_achievements_code ON achievements(code);
-- Persist the actual payout for idempotent replies even after reward balancing.
ALTER TABLE user_achievements ADD COLUMN IF NOT EXISTS claimed_resource_amount BIGINT
    CHECK (claimed_resource_amount > 0);

DO $$
DECLARE
    entry RECORD;
    new_reward_id BIGINT;
BEGIN
    FOR entry IN SELECT * FROM (VALUES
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
        -- Re-running V13 must not duplicate rewards or reset later balancing.
        IF NOT EXISTS (SELECT 1 FROM achievements a WHERE a.code = entry.code) THEN
            INSERT INTO reward_catalog(name, reward_type, resource_amount)
            VALUES ('Достижение: ' || entry.title, 'resource', entry.amount)
            RETURNING id INTO new_reward_id;
            INSERT INTO achievements(code, name, description, icon_url,
                achievement_type, tier, target_value, reward_id, is_active)
            VALUES (entry.code, entry.title, entry.title,
                'assets/achievements/' || entry.icon || '.png', entry.category,
                entry.tier, entry.target, new_reward_id, TRUE);
        END IF;
    END LOOP;
END $$;
COMMIT;


-- ===== V13__welcome_gift_and_automatic_task_rewards.sql =====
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


-- ===== V14__restore_required_unique_username.sql =====
-- Restore the intended account contract after legacy V9 removed username:
-- username is required/unique; display_name is optional and may be non-unique.
-- Forward-only and non-destructive: existing users, balances and relationships remain.

BEGIN;

ALTER TABLE public.users
    ADD COLUMN IF NOT EXISTS username VARCHAR(50);

ALTER TABLE public.users
    ADD COLUMN IF NOT EXISTS display_name VARCHAR(50);

-- Preserve valid usernames (including their display casing). For legacy
-- email-only accounts, derive a stable login from display_name or the email
-- prefix. Resolve case-insensitive duplicates by adding
-- the user's id; no user rows are deleted or merged.
DO $$
DECLARE
    user_row RECORD;
    base_name TEXT;
    candidate TEXT;
    suffix_counter INTEGER;
BEGIN
    FOR user_row IN
        SELECT id, username, display_name, email
        FROM public.users
        ORDER BY id
    LOOP
        candidate := NULLIF(BTRIM(REGEXP_REPLACE(
            BTRIM(COALESCE(user_row.username, '')),
            '[^[:alnum:]_.-]+', '_', 'g'
        ), '._-'), '');

        IF candidate IS NULL THEN
            base_name := LOWER(REGEXP_REPLACE(
                COALESCE(
                    NULLIF(BTRIM(user_row.display_name), ''),
                    NULLIF(SPLIT_PART(COALESCE(user_row.email, ''), '@', 1), ''),
                    'player'
                ),
                '[^[:alnum:]_.-]+', '_', 'g'
            ));
            base_name := BTRIM(base_name, '._-');
            IF base_name IS NULL OR base_name = '' THEN
                base_name := 'player';
            END IF;
            candidate := LEFT(base_name, 50);
        ELSE
            base_name := candidate;
        END IF;

        -- Enforce case-insensitive uniqueness even if an old exact-case index
        -- allowed two logins differing only by letter case.
        IF EXISTS (
            SELECT 1 FROM public.users other_user
            WHERE other_user.id <> user_row.id
              AND LOWER(other_user.username) = LOWER(candidate)
        ) THEN
            candidate := LEFT(base_name, GREATEST(1, 49 - LENGTH(user_row.id::TEXT)))
                         || '_' || user_row.id::TEXT;
        END IF;

        suffix_counter := 0;
        WHILE EXISTS (
            SELECT 1 FROM public.users other_user
            WHERE other_user.id <> user_row.id
              AND LOWER(other_user.username) = LOWER(candidate)
        ) LOOP
            suffix_counter := suffix_counter + 1;
            candidate := LEFT(base_name, GREATEST(1, 48 - LENGTH(user_row.id::TEXT) - LENGTH(suffix_counter::TEXT)))
                         || '_' || user_row.id::TEXT || '_' || suffix_counter::TEXT;
        END LOOP;

        UPDATE public.users
        SET username = candidate
        WHERE id = user_row.id;
    END LOOP;
END $$;

ALTER TABLE public.users
    ALTER COLUMN username SET NOT NULL;

ALTER TABLE public.users
    ALTER COLUMN display_name DROP NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS ux_users_username_ci
    ON public.users (LOWER(username));

COMMIT;


-- ===== V15__achievement_catalog.sql =====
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


-- ===== V17__persistent_http_sessions.sql =====
-- Ludo-Step: persist Spring HTTP sessions in PostgreSQL.
-- Safe additive migration: does not modify users, steps, resources, tasks or rewards.
-- Apply once to the existing ludostep database before starting the updated backend.

CREATE TABLE IF NOT EXISTS SPRING_SESSION (
    PRIMARY_ID CHAR(36) NOT NULL,
    SESSION_ID CHAR(36) NOT NULL,
    CREATION_TIME BIGINT NOT NULL,
    LAST_ACCESS_TIME BIGINT NOT NULL,
    MAX_INACTIVE_INTERVAL INTEGER NOT NULL,
    EXPIRY_TIME BIGINT NOT NULL,
    PRINCIPAL_NAME VARCHAR(100),
    CONSTRAINT SPRING_SESSION_PK PRIMARY KEY (PRIMARY_ID)
);

CREATE UNIQUE INDEX IF NOT EXISTS SPRING_SESSION_IX1
    ON SPRING_SESSION (SESSION_ID);

CREATE INDEX IF NOT EXISTS SPRING_SESSION_IX2
    ON SPRING_SESSION (EXPIRY_TIME);

CREATE INDEX IF NOT EXISTS SPRING_SESSION_IX3
    ON SPRING_SESSION (PRINCIPAL_NAME);

CREATE TABLE IF NOT EXISTS SPRING_SESSION_ATTRIBUTES (
    SESSION_PRIMARY_ID CHAR(36) NOT NULL,
    ATTRIBUTE_NAME VARCHAR(200) NOT NULL,
    ATTRIBUTE_BYTES BYTEA NOT NULL,
    CONSTRAINT SPRING_SESSION_ATTRIBUTES_PK
        PRIMARY KEY (SESSION_PRIMARY_ID, ATTRIBUTE_NAME),
    CONSTRAINT SPRING_SESSION_ATTRIBUTES_FK
        FOREIGN KEY (SESSION_PRIMARY_ID)
        REFERENCES SPRING_SESSION (PRIMARY_ID)
        ON DELETE CASCADE
);


-- ===== V18__main_routes.sql =====
\encoding UTF8
-- V18: route catalog and progress storage. Apply once, after V17, with backend stopped.
-- No user progress is credited here: the next backend stage initializes it atomically.
BEGIN;

LOCK TABLE routes, route_points, user_routes, places, unlocked_places, reward_catalog
    IN ACCESS EXCLUSIVE MODE;

-- Do not silently discard legacy data. No CASCADE drops are used.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM places) OR EXISTS (SELECT 1 FROM unlocked_places)
       OR EXISTS (SELECT 1 FROM reward_catalog WHERE reward_type = 'place' OR place_id IS NOT NULL) THEN
        RAISE EXCEPTION 'V18: legacy places or place rewards exist; migrate them explicitly before retrying';
    END IF;
END $$;

-- Replace the two legacy reward checks that mention place / place_id.
DO $$
DECLARE c record;
BEGIN
    FOR c IN SELECT conname FROM pg_constraint
        WHERE conrelid = 'reward_catalog'::regclass AND contype = 'c'
          AND (pg_get_constraintdef(oid) LIKE '%place_id%'
               OR pg_get_constraintdef(oid) LIKE '%''place''%')
    LOOP
        EXECUTE format('ALTER TABLE reward_catalog DROP CONSTRAINT %I', c.conname);
    END LOOP;
END $$;
ALTER TABLE reward_catalog DROP COLUMN place_id;
ALTER TABLE reward_catalog
    ADD CONSTRAINT reward_catalog_v18_type_check CHECK (reward_type IN ('bonus','route','item','resource')),
    ADD CONSTRAINT reward_catalog_v18_payload_check CHECK (
        (reward_type = 'bonus' AND bonuses_id IS NOT NULL AND route_id IS NULL AND item_id IS NULL AND resource_amount IS NULL) OR
        (reward_type = 'route' AND bonuses_id IS NULL AND route_id IS NOT NULL AND item_id IS NULL AND resource_amount IS NULL) OR
        (reward_type = 'item' AND bonuses_id IS NULL AND route_id IS NULL AND item_id IS NOT NULL AND resource_amount IS NULL) OR
        (reward_type = 'resource' AND bonuses_id IS NULL AND route_id IS NULL AND item_id IS NULL AND resource_amount IS NOT NULL AND resource_amount > 0)
    );
DROP TABLE unlocked_places;
DROP TABLE places;
ALTER TABLE route_points RENAME TO points;

-- Existing legacy routes remain intact but are not published automatically.
ALTER TABLE routes
    ADD COLUMN code VARCHAR(64),
    ADD COLUMN map_image_url TEXT,
    ADD COLUMN map_width INTEGER,
    ADD COLUMN map_height INTEGER,
    ADD COLUMN is_active BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN is_default BOOLEAN NOT NULL DEFAULT FALSE,
    ADD CONSTRAINT routes_v18_map_check CHECK (
        (map_width IS NULL AND map_height IS NULL AND map_image_url IS NULL) OR
        (map_width IS NOT NULL AND map_width > 0 AND map_height IS NOT NULL AND map_height > 0
         AND map_image_url IS NOT NULL AND btrim(map_image_url) <> '')
    ),
    ADD CONSTRAINT routes_v18_active_check CHECK (NOT is_active OR
        (code IS NOT NULL AND btrim(code) <> '' AND map_image_url IS NOT NULL)),
    ADD CONSTRAINT routes_v18_default_check CHECK (NOT is_default OR (is_active AND route_type = 'main'));
CREATE UNIQUE INDEX uq_routes_code ON routes(code) WHERE code IS NOT NULL;
CREATE UNIQUE INDEX uq_routes_default ON routes(is_default) WHERE is_default;

ALTER TABLE points
    ADD COLUMN code VARCHAR(64),
    ADD COLUMN image_url TEXT,
    ADD COLUMN position_x NUMERIC(12,10),
    ADD COLUMN position_y NUMERIC(12,10),
    ADD COLUMN path_geometry JSONB NOT NULL DEFAULT '[]'::jsonb,
    ADD COLUMN reward_id BIGINT REFERENCES reward_catalog(id) ON DELETE RESTRICT,
    ADD CONSTRAINT points_v18_position_check CHECK (
        (position_x IS NULL AND position_y IS NULL) OR
        (position_x IS NOT NULL AND position_y IS NOT NULL AND position_x BETWEEN 0 AND 1 AND position_y BETWEEN 0 AND 1)
    ),
    ADD CONSTRAINT points_v18_geometry_check CHECK (
        jsonb_typeof(path_geometry) = 'array' AND NOT jsonb_path_exists(path_geometry,
          '$[*] ? (@.type() != "object" || ! (exists(@.x)) || ! (exists(@.y)) || @.x.type() != "number" || @.y.type() != "number" || @.x < 0 || @.x > 1 || @.y < 0 || @.y > 1)')
    );
CREATE UNIQUE INDEX uq_points_route_code ON points(route_id, code) WHERE code IS NOT NULL;

CREATE TABLE unlocked_points (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    point_id BIGINT NOT NULL REFERENCES points(id) ON DELETE RESTRICT,
    unlocked_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, point_id)
);
CREATE INDEX idx_unlocked_points_point ON unlocked_points(point_id);

ALTER TABLE user_routes
    ADD COLUMN is_selected BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN credited_steps BIGINT NOT NULL DEFAULT 0 CHECK (credited_steps >= 0);
CREATE UNIQUE INDEX uq_user_routes_selected ON user_routes(user_id) WHERE is_selected;

-- Global per-user/day high-water mark, NOT per-route: switching cannot reuse steps.
-- Future backend must update this and user_routes in the same transaction, including
-- steps discarded after completion. Late deltas go to the selected route at processing time.
CREATE TABLE daily_route_accruals (
    user_id BIGINT NOT NULL,
    step_date DATE NOT NULL,
    processed_steps INTEGER NOT NULL CHECK (processed_steps >= 0),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, step_date),
    FOREIGN KEY (user_id, step_date) REFERENCES daily_steps(user_id, step_date) ON DELETE CASCADE
);

-- Asset paths are the contract for the future Flutter stage, not server files.
INSERT INTO routes(code, name, description, route_type, total_distance, cover_image_url,
                   map_image_url, map_width, map_height, is_active, is_default)
VALUES ('hobbiton_to_mount_doom', 'Путь к Роковой горе',
        'Путешествие Фродо и Сэма от Шира до Роковой горы.', 'main', 2863,
        NULL, 'assets/routes/middle_earth.png', 1536, 1024, TRUE, TRUE);

-- Geometry from ludostep-main-route(4).json, normalized to the top-left origin.
-- Each path_geometry contains only intermediate bends from the preceding point.
INSERT INTO points(route_id, code, name, description, image_url, point_order, point_type,
                   distance_from_start, position_x, position_y, path_geometry)
SELECT r.id, v.code, v.name, v.description, v.image_url, v.point_order, v.point_type,
       v.distance, v.x, v.y, v.geometry::jsonb
FROM routes r CROSS JOIN (VALUES
    ('hobbiton', 'Хоббитон (Шир)', 'Среди зелёных холмов Шира расположился уютный Хоббитон — дом Фродо Бэггинса. Именно здесь начинается путешествие, которому суждено изменить судьбу Средиземья. Оставив позади родные тропы, тихие поля и привычный уют, Фродо отправляется в неизвестность.', 'assets/routes/hobbiton.png', 1, 'start', 0, 0.2460937500, 0.2773437500, '[]'),
    ('buckleberry_ferry', 'Переправа Баклбери', NULL, NULL, 2, 'location', 113, 0.3001302083, 0.3007812500, '[{"x":0.2623697916666667,"y":0.2919921875},{"x":0.2799479166666667,"y":0.2998046875}]'),
    ('old_forest', 'Старый Лес', NULL, NULL, 3, 'location', 121, 0.3144531250, 0.2890625000, '[{"x":0.3040364583333333,"y":0.296875}]'),
    ('tom_bombadil', 'Дом Тома Бомбадила', NULL, NULL, 4, 'location', 158, 0.3177083333, 0.3105468750, '[]'),
    ('barrow_downs', 'Могильники', NULL, NULL, 5, 'location', 185, 0.3307291667, 0.3261718750, '[{"x":0.3248697916666667,"y":0.3232421875}]'),
    ('bree', 'Бри', NULL, NULL, 6, 'location', 217, 0.3515625000, 0.2958984375, '[{"x":0.3359375,"y":0.3212890625},{"x":0.341796875,"y":0.314453125},{"x":0.345703125,"y":0.3076171875}]'),
    ('weathertop', 'Заверть', NULL, NULL, 7, 'location', 386, 0.3691406250, 0.2558593750, '[{"x":0.3580729166666667,"y":0.287109375},{"x":0.36328125,"y":0.27734375},{"x":0.3665364583333333,"y":0.267578125}]'),
    ('rivendell', 'Ривенделл', NULL, NULL, 8, 'location', 737, 0.4498697917, 0.2646484375, '[{"x":0.3776041666666667,"y":0.2548828125},{"x":0.3919270833333333,"y":0.2548828125},{"x":0.3997395833333333,"y":0.2587890625},{"x":0.4069010416666667,"y":0.26171875},{"x":0.4153645833333333,"y":0.259765625},{"x":0.4264322916666667,"y":0.25390625},{"x":0.4348958333333333,"y":0.251953125},{"x":0.443359375,"y":0.251953125},{"x":0.4479166666666667,"y":0.2568359375}]'),
    ('caradhras', 'Карадрас', NULL, NULL, 9, 'location', 1207, 0.4674479167, 0.3798828125, '[{"x":0.4479166666666667,"y":0.294921875},{"x":0.4427083333333333,"y":0.31640625},{"x":0.4388020833333333,"y":0.337890625},{"x":0.4329427083333333,"y":0.361328125},{"x":0.4264322916666667,"y":0.376953125},{"x":0.4329427083333333,"y":0.3837890625},{"x":0.4427083333333333,"y":0.3837890625},{"x":0.4537760416666667,"y":0.3818359375}]'),
    ('moria', 'Мория', NULL, NULL, 10, 'location', 1284, 0.4628906250, 0.4121093750, '[{"x":0.4557291666666667,"y":0.38671875},{"x":0.4498697916666667,"y":0.3955078125},{"x":0.4479166666666667,"y":0.41015625},{"x":0.4544270833333333,"y":0.4130859375}]'),
    ('lothlorien', 'Лотлориэн', NULL, NULL, 11, 'location', 1481, 0.5279947917, 0.4531250000, '[{"x":0.4778645833333333,"y":0.4228515625},{"x":0.4895833333333333,"y":0.435546875},{"x":0.5,"y":0.447265625},{"x":0.5130208333333334,"y":0.453125}]'),
    ('argonath', 'Аргонат', NULL, NULL, 12, 'location', 2073, 0.5755208333, 0.4960937500, '[{"x":0.5442708333333334,"y":0.455078125},{"x":0.5520833333333334,"y":0.4580078125},{"x":0.5579427083333334,"y":0.466796875},{"x":0.5625,"y":0.4736328125},{"x":0.5690104166666666,"y":0.4775390625},{"x":0.57421875,"y":0.4833984375},{"x":0.576171875,"y":0.490234375}]'),
    ('amon_hen', 'Амон Хен', NULL, NULL, 13, 'location', 2107, 0.5709635417, 0.5048828125, '[]'),
    ('emyn_muil', 'Эмин-Муиль', NULL, NULL, 14, 'location', 2226, 0.6054687500, 0.5000000000, '[{"x":0.5768229166666666,"y":0.5048828125},{"x":0.5833333333333334,"y":0.5078125},{"x":0.5930989583333334,"y":0.5078125},{"x":0.599609375,"y":0.50390625}]'),
    ('dead_marshes', 'Мёртвые болота', NULL, NULL, 15, 'location', 2287, 0.6497395833, 0.5312500000, '[{"x":0.6158854166666666,"y":0.509765625},{"x":0.62890625,"y":0.5146484375},{"x":0.6393229166666666,"y":0.5205078125},{"x":0.64453125,"y":0.525390625}]'),
    ('black_gate', 'Чёрные Врата (Мораннон)', NULL, NULL, 16, 'location', 2374, 0.6881510417, 0.5537109375, '[{"x":0.6634114583333334,"y":0.5361328125},{"x":0.6731770833333334,"y":0.5439453125},{"x":0.6822916666666666,"y":0.5498046875}]'),
    ('ithilien', 'Итилиэн', NULL, NULL, 17, 'location', 2451, 0.6523437500, 0.5966796875, '[{"x":0.677734375,"y":0.560546875},{"x":0.6666666666666666,"y":0.568359375},{"x":0.6569010416666666,"y":0.5791015625},{"x":0.6529947916666666,"y":0.5869140625}]'),
    ('cirith_ungol', 'Кирит Унгол', NULL, NULL, 18, 'location', 2596, 0.6894531250, 0.6289062500, '[{"x":0.6575520833333334,"y":0.61328125},{"x":0.658203125,"y":0.6279296875},{"x":0.6608072916666666,"y":0.640625},{"x":0.6673177083333334,"y":0.642578125},{"x":0.677734375,"y":0.638671875}]'),
    ('mount_doom', 'Роковая гора (Ородруин)', NULL, NULL, 19, 'finish', 2863, 0.7747395833, 0.6318359375, '[{"x":0.70703125,"y":0.6259765625},{"x":0.716796875,"y":0.6181640625},{"x":0.7180989583333334,"y":0.6015625},{"x":0.7259114583333334,"y":0.5859375},{"x":0.7376302083333334,"y":0.5810546875},{"x":0.7513020833333334,"y":0.583984375},{"x":0.7604166666666666,"y":0.5888671875},{"x":0.7682291666666666,"y":0.5966796875},{"x":0.7708333333333334,"y":0.60546875},{"x":0.7734375,"y":0.6162109375}]')
) AS v(code, name, description, image_url, point_order, point_type, distance, x, y, geometry)
WHERE r.code = 'hobbiton_to_mount_doom';

-- Fail the entire migration if the seed is incomplete.
DO $$
DECLARE n integer; bends integer; last_distance numeric;
BEGIN
    SELECT count(*), sum(jsonb_array_length(p.path_geometry)), max(p.distance_from_start)
    INTO n, bends, last_distance
    FROM points p JOIN routes r ON r.id = p.route_id WHERE r.code = 'hobbiton_to_mount_doom';
    IF n <> 19 OR bends <> 72 OR last_distance <> 2863 THEN
        RAISE EXCEPTION 'V18: invalid route seed';
    END IF;
END $$;
COMMIT;


-- ===== V19__step_length_65cm.sql =====
\encoding UTF8
BEGIN;
LOCK TABLE user_routes IN ACCESS EXCLUSIVE MODE;
-- Preserve the published distance, including completed and paused journeys.
-- Do not reset credited_steps, daily watermarks or unlocked_points.
ALTER TABLE user_routes ADD COLUMN distance_cm BIGINT NOT NULL DEFAULT 0 CHECK (distance_cm >= 0);
UPDATE user_routes SET distance_cm = (progress_distance * 100000)::bigint;
COMMIT;

-- ===== V20__route_locations_update.sql =====
\encoding UTF8
BEGIN;
LOCK TABLE routes, user_routes, points, unlocked_points IN ACCESS EXCLUSIVE MODE;
DELETE FROM unlocked_points WHERE point_id IN (SELECT p.id FROM points p JOIN routes r ON r.id=p.route_id WHERE r.code='hobbiton_to_mount_doom' AND p.code='old_forest');
DELETE FROM points WHERE route_id=(SELECT id FROM routes WHERE code='hobbiton_to_mount_doom') AND code='old_forest';
UPDATE points SET point_order=point_order+100 WHERE route_id=(SELECT id FROM routes WHERE code='hobbiton_to_mount_doom');
INSERT INTO points(route_id,code,name,point_order,point_type,distance_from_start,position_x,position_y,path_geometry,description,image_url)
SELECT r.id,v.code,v.name,v.ord,v.kind,v.km,v.x,v.y,v.geometry::jsonb,v.description,v.image_url FROM routes r CROSS JOIN (VALUES
('hobbiton','Хоббитон (Шир)',1,'start',0,0.24609375,0.27734375,'[]','Среди зелёных холмов Шира раскинулся Хоббитон — тихое поселение, где жизнь течёт размеренно, а за круглыми дверями уютных нор всегда найдётся место для доброй беседы и сытного ужина.

Здесь, в Бэг-Энде, долгие годы жил Бильбо Бэггинс, оставивший своему племяннику Фродо необычное наследство — таинственное золотое кольцо. Когда Гэндальф раскрывает его истинную природу, привычный мир Фродо меняется навсегда.

Покинув родной дом вместе с Сэмом и Пиппином, Фродо отправляется в неизвестность. Позади остаются знакомые тропы и зелёные холмы, а впереди лежит дорога, от которой зависит судьба всего Средиземья.','assets/routes/hobbiton.png'),
('buckleberry_ferry','Переправа Баклбери',2,'location',113,0.3001302083333333,0.30078125,'[{"x":0.2623697916666667,"y":0.2919921875},{"x":0.2799479166666667,"y":0.2998046875}]','На берегах широкой Брендивайны находится переправа Баклбери, соединяющая земли Шира с Баклендом. Небольшой паром служит привычным средством переправы для местных жителей.

Однако для Фродо и его спутников эта дорога становится спасением от таинственных Чёрных Всадников, преследующих их с самого Хоббитона. После встречи с фермером Мэгготом хоббиты продолжают путь к переправе, по дороге встречают Мерри и вместе с ним добираются до парома.

Перебравшись на противоположный берег, Фродо замечает тёмную фигуру, оставшуюся позади. Опасность на время отступает, но становится ясно, что даже знакомые земли Шира больше не могут служить надёжным убежищем.','assets/routes/buckleberry_ferry.png'),
('tom_bombadil','Дом Тома Бомбадила',3,'location',158,0.3177083333333333,0.310546875,'[{"x":0.30859375,"y":0.298828125},{"x":0.3138020833333333,"y":0.30078125}]','На окраине Старого Леса, у подножия холмов, стоит дом Тома Бомбадила — одного из самых загадочных обитателей Средиземья.

Путь к нему пролегает через древний лес, деревья которого не любят незваных гостей. Здесь хоббиты попадают в ловушку Старой Ивы, но неожиданное появление Тома спасает их от беды. Одной лишь песней он усмиряет своенравное дерево и приглашает путников в свой дом.

Под гостеприимным кровом Тома и его супруги хоббиты находят долгожданный покой. За беседами они узнают предания о минувших эпохах, а Фродо становится свидетелем удивительного явления: Единое Кольцо не властно над Бомбадилом. Кто он и откуда пришёл, остаётся одной из неразгаданных тайн Средиземья.','assets/routes/tom_bombadil.png'),
('barrow_downs','Могильники',4,'location',185,0.3313802083333333,0.314453125,'[{"x":0.3216145833333333,"y":0.3134765625},{"x":0.3268229166666667,"y":0.314453125}]','Среди безмолвных холмов возвышаются древние курганы, хранящие память о королях и воинах давно исчезнувших северных королевств. Когда-то здесь хоронили знатных людей, но со временем в этих местах поселились зловещие духи.

Покинув дом Тома Бомбадила, хоббиты сбиваются с пути в густом тумане и попадают в плен к одному из обитателей курганов. Очнувшись среди холодных камней, Фродо оказывается перед тяжёлым выбором: спастись самому или остаться рядом с друзьями.

Вспомнив песню, которой его научил Том Бомбадил, Фродо зовёт на помощь. Вскоре солнечный свет проникает в мрачные глубины кургана, рассеивая власть древнего духа. Среди сокровищ погребения Том находит для каждого из хоббитов клинок работы мастеров погибшего северного королевства.','assets/routes/barrow_downs.png'),
('bree','Бри',5,'location',217,0.3515625,0.2958984375,'[{"x":0.3372395833333333,"y":0.314453125},{"x":0.34375,"y":0.3115234375},{"x":0.3483072916666667,"y":0.3056640625}]','На пересечении древних дорог расположилось Бри — необычное поселение, где люди и хоббиты издавна живут по соседству. Сердцем местной жизни служит трактир «Гарцующий пони», принимающий путешественников со всех концов окрестных земель.

В общем зале трактира среди разговоров местных жителей и заезжих путников внимание Фродо привлекает незнакомец в потёртом дорожном плаще. Сидя в тени, он внимательно наблюдает за хоббитами. Хозяин трактира называет его Странником — одним из следопытов Севера.

Неосторожность Фродо в трактире привлекает нежелательное внимание, и опасность вновь настигает хоббитов. Получив оставленное Гэндальфом письмо, они решают довериться незнакомцу. Отныне их проводником становится Арагорн — наследник древнего рода королей.','assets/routes/bree.png'),
('weathertop','Заверть',6,'location',386,0.369140625,0.255859375,'[{"x":0.3580729166666667,"y":0.287109375},{"x":0.36328125,"y":0.27734375},{"x":0.3665364583333333,"y":0.267578125}]',NULL,NULL),
('rivendell','Ривенделл',7,'location',737,0.4498697916666667,0.2646484375,'[{"x":0.3776041666666667,"y":0.2548828125},{"x":0.3919270833333333,"y":0.2548828125},{"x":0.3997395833333333,"y":0.2587890625},{"x":0.4069010416666667,"y":0.26171875},{"x":0.4153645833333333,"y":0.259765625},{"x":0.4264322916666667,"y":0.25390625},{"x":0.4348958333333333,"y":0.251953125},{"x":0.443359375,"y":0.251953125},{"x":0.4479166666666667,"y":0.2568359375}]',NULL,NULL),
('caradhras','Карадрас',8,'location',1207,0.4674479166666667,0.3798828125,'[{"x":0.4479166666666667,"y":0.294921875},{"x":0.4427083333333333,"y":0.31640625},{"x":0.4388020833333333,"y":0.337890625},{"x":0.4329427083333333,"y":0.361328125},{"x":0.4296875,"y":0.375},{"x":0.4329427083333333,"y":0.3837890625},{"x":0.4427083333333333,"y":0.3837890625},{"x":0.4537760416666667,"y":0.3818359375}]',NULL,NULL),
('moria','Мория',9,'location',1284,0.462890625,0.412109375,'[{"x":0.4485677083333333,"y":0.384765625},{"x":0.4420572916666667,"y":0.388671875},{"x":0.4322916666666667,"y":0.4013671875},{"x":0.4309895833333333,"y":0.408203125},{"x":0.4342447916666667,"y":0.4130859375},{"x":0.4427083333333333,"y":0.4150390625},{"x":0.4518229166666667,"y":0.4150390625}]',NULL,NULL),
('lothlorien','Лотлориэн',10,'location',1481,0.5279947916666666,0.453125,'[{"x":0.4778645833333333,"y":0.4228515625},{"x":0.4895833333333333,"y":0.435546875},{"x":0.5,"y":0.447265625},{"x":0.5130208333333334,"y":0.453125}]',NULL,NULL),
('argonath','Аргонат',11,'location',2073,0.5755208333333334,0.49609375,'[{"x":0.5442708333333334,"y":0.455078125},{"x":0.5520833333333334,"y":0.4580078125},{"x":0.5579427083333334,"y":0.466796875},{"x":0.5625,"y":0.4736328125},{"x":0.5690104166666666,"y":0.4775390625},{"x":0.57421875,"y":0.4833984375},{"x":0.576171875,"y":0.490234375}]',NULL,NULL),
('amon_hen','Амон Хен',12,'location',2107,0.5716145833333334,0.505859375,'[]',NULL,NULL),
('emyn_muil','Эмин-Муиль',13,'location',2226,0.60546875,0.5,'[{"x":0.5774739583333334,"y":0.5068359375},{"x":0.5846354166666666,"y":0.5068359375},{"x":0.5930989583333334,"y":0.505859375},{"x":0.599609375,"y":0.50390625}]',NULL,NULL),
('dead_marshes','Мёртвые болота',14,'location',2287,0.6497395833333334,0.53125,'[{"x":0.6158854166666666,"y":0.509765625},{"x":0.62890625,"y":0.5146484375},{"x":0.6393229166666666,"y":0.5205078125},{"x":0.64453125,"y":0.525390625}]',NULL,NULL),
('black_gate','Чёрные Врата (Мораннон)',15,'location',2374,0.6881510416666666,0.5537109375,'[{"x":0.6634114583333334,"y":0.5361328125},{"x":0.6731770833333334,"y":0.5439453125},{"x":0.6822916666666666,"y":0.5498046875}]',NULL,NULL),
('ithilien','Хеннет Аннун (Итилиэн)',16,'location',2467,0.6529947916666666,0.603515625,'[{"x":0.677734375,"y":0.560546875},{"x":0.6666666666666666,"y":0.568359375},{"x":0.6569010416666666,"y":0.5791015625},{"x":0.6529947916666666,"y":0.5869140625}]',NULL,NULL),
('minas_morgul','Минас Моргул',17,'location',2566,0.69140625,0.630859375,'[{"x":0.6575520833333334,"y":0.61328125},{"x":0.658203125,"y":0.6279296875},{"x":0.6608072916666666,"y":0.640625},{"x":0.6673177083333334,"y":0.642578125},{"x":0.6770833333333334,"y":0.640625},{"x":0.68359375,"y":0.634765625}]',NULL,NULL),
('cirith_ungol','Кирит Унгол',18,'location',2596,0.7018229166666666,0.6201171875,'[{"x":0.693359375,"y":0.6259765625},{"x":0.6966145833333334,"y":0.6220703125}]',NULL,NULL),
('mount_doom','Роковая гора (Ородруин)',19,'finish',2863,0.7747395833333334,0.6318359375,'[{"x":0.70703125,"y":0.6259765625},{"x":0.716796875,"y":0.6181640625},{"x":0.7180989583333334,"y":0.6015625},{"x":0.7259114583333334,"y":0.5859375},{"x":0.7376302083333334,"y":0.5810546875},{"x":0.7513020833333334,"y":0.583984375},{"x":0.7604166666666666,"y":0.5888671875},{"x":0.7682291666666666,"y":0.5966796875},{"x":0.7708333333333334,"y":0.60546875},{"x":0.7734375,"y":0.6162109375}]','Среди выжженных равнин Мордора возвышается Роковая гора, известная также под именем Ородруин. Над её вершиной клубятся облака дыма и пепла, а потоки раскалённой лавы прорезают безжизненную землю. Немногим путникам удавалось приблизиться к этому суровому и негостеприимному месту.

Именно здесь, в глубинах горы, во Вторую эпоху Саурон выковал Единое Кольцо, вложив в него значительную часть своей силы. Лишь в том огне, в котором Кольцо было создано, его можно уничтожить и лишить Тёмного Властелина могущества.

К Роковой горе ведёт долгий путь через леса, горные перевалы, древние земли и владения врага. Здесь находится конечная цель путешествия Фродо, от достижения которой зависит судьба всего Средиземья.','assets/routes/mount_doom.png')
) AS v(code,name,ord,kind,km,x,y,geometry,description,image_url) WHERE r.code='hobbiton_to_mount_doom'
ON CONFLICT (route_id,code) WHERE code IS NOT NULL DO UPDATE SET name=EXCLUDED.name,point_order=EXCLUDED.point_order,point_type=EXCLUDED.point_type,distance_from_start=EXCLUDED.distance_from_start,position_x=EXCLUDED.position_x,position_y=EXCLUDED.position_y,path_geometry=EXCLUDED.path_geometry,description=EXCLUDED.description,image_url=EXCLUDED.image_url;
INSERT INTO unlocked_points(user_id,point_id)
SELECT ur.user_id,p.id FROM user_routes ur JOIN routes r ON r.id=ur.route_id JOIN points p ON p.route_id=r.id
WHERE r.code='hobbiton_to_mount_doom' AND p.distance_from_start<=ur.progress_distance
ON CONFLICT DO NOTHING;
DO $$ BEGIN
IF (SELECT count(*) FROM points p JOIN routes r ON r.id=p.route_id WHERE r.code='hobbiton_to_mount_doom') <> 19 OR (SELECT sum(jsonb_array_length(p.path_geometry)) FROM points p JOIN routes r ON r.id=p.route_id WHERE r.code='hobbiton_to_mount_doom') <> 80 THEN RAISE EXCEPTION 'V20: invalid route'; END IF;
END $$;
COMMIT;
