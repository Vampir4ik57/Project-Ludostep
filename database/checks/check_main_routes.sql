\encoding UTF8
-- Read-only verification after V20. Run with psql -v ON_ERROR_STOP=1.
BEGIN TRANSACTION READ ONLY;
DO $$
DECLARE
    rid bigint;
    n integer;
    bends integer;
    distances numeric[];
BEGIN
    IF to_regclass('places') IS NOT NULL OR to_regclass('unlocked_places') IS NOT NULL
       OR to_regclass('route_points') IS NOT NULL OR to_regclass('points') IS NULL
       OR to_regclass('unlocked_points') IS NULL OR to_regclass('daily_route_accruals') IS NULL THEN
        RAISE EXCEPTION 'V20: unexpected route schema';
    END IF;
    IF EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = current_schema()
               AND table_name = 'reward_catalog' AND column_name = 'place_id') THEN
        RAISE EXCEPTION 'V20: obsolete place_id remains';
    END IF;
    SELECT id INTO STRICT rid FROM routes WHERE code = 'hobbiton_to_mount_doom'
        AND is_active AND is_default AND route_type = 'main' AND total_distance = 2863
        AND map_width = 1536 AND map_height = 1024;
    SELECT count(*), sum(jsonb_array_length(path_geometry)), array_agg(distance_from_start ORDER BY point_order)
    INTO n, bends, distances FROM points WHERE route_id = rid;
    IF n <> 19 OR bends <> 80 OR distances IS DISTINCT FROM
        ARRAY[0,113,158,185,217,386,737,1207,1284,1481,2073,2107,2226,2287,2374,2467,2566,2596,2863]::numeric[] THEN
        RAISE EXCEPTION 'V20: invalid route distances or geometry count';
    END IF;
    IF EXISTS (SELECT 1 FROM points WHERE route_id = rid AND
        (code IS NULL OR position_x IS NULL OR position_y IS NULL OR reward_id IS NOT NULL
         OR point_order NOT BETWEEN 1 AND 19)) THEN
        RAISE EXCEPTION 'V20: invalid point metadata';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM points WHERE route_id = rid AND point_order = 1 AND code = 'hobbiton'
        AND point_type = 'start' AND path_geometry = '[]'::jsonb AND description IS NOT NULL AND image_url IS NOT NULL)
       OR NOT EXISTS (SELECT 1 FROM points WHERE route_id = rid AND point_order = 19 AND code = 'mount_doom' AND point_type = 'finish') THEN
        RAISE EXCEPTION 'V20: missing route endpoints';
    END IF;
    IF EXISTS (SELECT 1 FROM points WHERE route_id = rid AND ((point_order IN (1,2,3,4,5,19) AND (description IS NULL OR image_url IS NULL)) OR (point_order NOT IN (1,2,3,4,5,19) AND (description IS NOT NULL OR image_url IS NOT NULL)))) THEN
        RAISE EXCEPTION 'V20: unexpected diary seed';
    END IF;
    IF EXISTS (SELECT 1 FROM daily_route_accruals a JOIN daily_steps d USING(user_id,step_date)
               WHERE a.processed_steps > d.step_count) THEN
        RAISE EXCEPTION 'V20: processed steps exceed source totals';
    END IF;
    RAISE NOTICE 'V20 OK: 19 points, 80 bends, 2863 km';
END $$;
SELECT r.code, r.total_distance, r.map_width, r.map_height, r.is_default,
       count(p.id) AS points, sum(jsonb_array_length(p.path_geometry)) AS bends
FROM routes r JOIN points p ON p.route_id = r.id
WHERE r.code = 'hobbiton_to_mount_doom' GROUP BY r.id;
SELECT p.point_order, p.code, p.name, p.distance_from_start AS cumulative_km,
       p.distance_from_start - lag(p.distance_from_start,1,0::numeric) OVER (ORDER BY p.point_order) AS segment_km,
       p.position_x, p.position_y, jsonb_array_length(p.path_geometry) AS bends
FROM points p JOIN routes r ON r.id = p.route_id
WHERE r.code = 'hobbiton_to_mount_doom' ORDER BY p.point_order;
COMMIT;
