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
