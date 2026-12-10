\encoding UTF8

-- Read-only verification for V12__wheel_backend.sql.
-- Run: psql -U postgres -d ludostep -v ON_ERROR_STOP=1 -f ".\\database\\checks\\check_wheel_backend.sql"

SELECT code, name, spin_cost, is_active
FROM wheels
WHERE code = 'ADVENTURE';

SELECT code, display_name, weight, sort_order, is_active
FROM wheel_prize_categories
ORDER BY sort_order;

SELECT SUM(weight) AS category_total
FROM wheel_prize_categories
WHERE is_active = TRUE;

SELECT code, display_name, weight, sort_order
FROM wheel_rarity_weights
ORDER BY sort_order;

SELECT SUM(weight) AS rarity_total
FROM wheel_rarity_weights;

SELECT code, name, bonus_type, effect_value, duration_days, is_active
FROM bonuses
WHERE code IN (
    'MULTIPLIER_15_1D', 'MULTIPLIER_15_2D', 'MULTIPLIER_15_3D',
    'MULTIPLIER_15_3D_LEGENDARY',
    'MULTIPLIER_20_1D_COMMON', 'MULTIPLIER_20_1D',
    'MULTIPLIER_20_2D', 'MULTIPLIER_20_3D', 'STREAK_FREEZE'
)
ORDER BY code;

SELECT code, name, item_type, image_url, is_active
FROM items
WHERE code IN (
    'WHEEL_FRAME_EMERALD_VINE',
    'WHEEL_BACKGROUND_MISTY_RUINS',
    'TITLE_LUCKY'
)
ORDER BY code;

SELECT to_regclass('public.user_profile_cosmetics') AS cosmetics_table,
       to_regclass('public.wheel_prize_categories') AS category_table,
       to_regclass('public.wheel_rarity_weights') AS rarity_table;

DO $$
DECLARE
    category_total INTEGER;
    rarity_total INTEGER;
    missing_items INTEGER;
    missing_bonuses INTEGER;
BEGIN
    SELECT COALESCE(SUM(weight), 0)
      INTO category_total
      FROM wheel_prize_categories
     WHERE is_active = TRUE;

    SELECT COALESCE(SUM(weight), 0)
      INTO rarity_total
      FROM wheel_rarity_weights;

    SELECT COUNT(*)
      INTO missing_items
      FROM (VALUES
          ('WHEEL_FRAME_EMERALD_VINE'),
          ('WHEEL_BACKGROUND_MISTY_RUINS'),
          ('TITLE_LUCKY')
      ) AS expected(code)
     WHERE NOT EXISTS (SELECT 1 FROM items i WHERE i.code = expected.code AND i.is_active);

    SELECT COUNT(*)
      INTO missing_bonuses
      FROM (VALUES
          ('MULTIPLIER_15_1D'),
          ('MULTIPLIER_15_2D'),
          ('MULTIPLIER_15_3D'),
          ('MULTIPLIER_15_3D_LEGENDARY'),
          ('MULTIPLIER_20_1D_COMMON'),
          ('MULTIPLIER_20_1D'),
          ('MULTIPLIER_20_2D'),
          ('MULTIPLIER_20_3D'),
          ('STREAK_FREEZE')
      ) AS expected(code)
     WHERE NOT EXISTS (SELECT 1 FROM bonuses b WHERE b.code = expected.code AND b.is_active);

    IF NOT EXISTS (SELECT 1 FROM wheels WHERE code = 'ADVENTURE' AND is_active AND spin_cost = 100) THEN
        RAISE EXCEPTION 'Wheel ADVENTURE is missing or has an unexpected price';
    END IF;
    IF category_total <> 100 THEN
        RAISE EXCEPTION 'Wheel category weights must sum to 100, got %', category_total;
    END IF;
    IF rarity_total <> 100 THEN
        RAISE EXCEPTION 'Wheel rarity weights must sum to 100, got %', rarity_total;
    END IF;
    IF missing_items <> 0 THEN
        RAISE EXCEPTION 'Wheel cosmetic catalog is incomplete: % items missing', missing_items;
    END IF;
    IF missing_bonuses <> 0 THEN
        RAISE EXCEPTION 'Wheel bonus catalog is incomplete: % bonuses missing', missing_bonuses;
    END IF;
    IF to_regclass('public.user_profile_cosmetics') IS NULL THEN
        RAISE EXCEPTION 'user_profile_cosmetics table is missing';
    END IF;
END $$;

SELECT 'WHEEL_BACKEND_SCHEMA_OK' AS verification_result;
