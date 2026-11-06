DROP DATABASE IF EXISTS ludostep WITH (FORCE);
CREATE DATABASE ludostep WITH ENCODING = 'UTF8' TEMPLATE = template0;
\connect ludostep

BEGIN;

CREATE TABLE users (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username VARCHAR(50) NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    date_registration TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    date_last_login TIMESTAMPTZ
);

CREATE TABLE resources (
    user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    amount BIGINT NOT NULL DEFAULT 0,
    earn_total BIGINT NOT NULL DEFAULT 0,
    spent_total BIGINT NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (amount >= 0 AND earn_total >= 0 AND spent_total >= 0)
);

CREATE TABLE settings (
    user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    language VARCHAR(10) NOT NULL DEFAULT 'ru',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    notifications_enabled BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE daily_steps (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    step_date DATE NOT NULL,
    step_count INTEGER NOT NULL CHECK (step_count >= 0),
    synced_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (user_id, step_date)
);

CREATE TABLE resource_transactions (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    amount BIGINT NOT NULL CHECK (amount > 0),
    transaction_type VARCHAR(20) NOT NULL
        CHECK (transaction_type IN ('earn', 'spend', 'refund', 'adjustment')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE routes (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    description TEXT,
    route_type VARCHAR(30) NOT NULL 
	CHECK (route_type IN ('main', 'secondary')),
    total_distance NUMERIC(12,3) NOT NULL CHECK (total_distance > 0),
    cover_image_url TEXT
);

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

CREATE TABLE places (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(150) NOT NULL,
    description TEXT,
    image_url TEXT,
    place_type VARCHAR(30) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    address TEXT
);

CREATE TABLE unlocked_places (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    place_id BIGINT NOT NULL REFERENCES places(id) ON DELETE RESTRICT,
    unlocked_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, place_id)
);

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

CREATE TABLE rarities (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(50) NOT NULL UNIQUE,
    sort_order INTEGER NOT NULL,
    color_code VARCHAR(20) NOT NULL,
    description TEXT
);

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

CREATE TABLE user_inventory (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    item_id BIGINT NOT NULL REFERENCES items(id) ON DELETE RESTRICT,
    quantity INTEGER NOT NULL DEFAULT 1 CHECK (quantity > 0),
    is_active BOOLEAN NOT NULL DEFAULT FALSE,
    obtained_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (user_id, item_id)
);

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

CREATE TABLE wheels (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name VARCHAR(120) NOT NULL,
    description TEXT,
    spin_cost BIGINT NOT NULL CHECK (spin_cost >= 0),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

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

CREATE TABLE user_achievements (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    achievement_id BIGINT NOT NULL REFERENCES achievements(id) ON DELETE RESTRICT,
    unlocked_at TIMESTAMPTZ,
    current_value NUMERIC(14,3) NOT NULL DEFAULT 0 CHECK (current_value >= 0),
    reward_claimed_at TIMESTAMPTZ,
    PRIMARY KEY (user_id, achievement_id)
);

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

COMMIT;