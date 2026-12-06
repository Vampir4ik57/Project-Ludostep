-- =========================================
-- LudoStep: тестовая схема базы данных PostgreSQL
-- =========================================

-- ВНИМАНИЕ:
-- Скрипт удаляет существующую базу данных ludostep_test
-- вместе со всеми хранящимися в ней данными.

DROP DATABASE IF EXISTS ludostep_test WITH (FORCE);
CREATE DATABASE ludostep_test WITH ENCODING = 'UTF8' TEMPLATE = template0;
\connect ludostep_test
\encoding UTF8

BEGIN;

-- =========================================
-- Создание таблиц
-- =========================================

-- Пользователи приложения и данные для авторизации
CREATE TABLE users (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    display_name VARCHAR(50) NOT NULL,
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
        CHECK (item_type IN (
            'avatar',
            'avatar_frame',
            'title',
            'profile_background'
        )),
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

-- Monotonic per-account version for coherent mobile resource snapshots.
ALTER TABLE resources ADD COLUMN resource_version BIGINT NOT NULL DEFAULT 0
    CHECK (resource_version >= 0);
-- An internal game operation may debit its cost at most once.
ALTER TABLE resource_transactions ADD COLUMN operation_id UUID;
CREATE UNIQUE INDEX uq_resource_transactions_operation
    ON resource_transactions (user_id, operation_id) WHERE operation_id IS NOT NULL;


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
