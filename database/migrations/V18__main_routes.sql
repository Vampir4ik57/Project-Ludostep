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
