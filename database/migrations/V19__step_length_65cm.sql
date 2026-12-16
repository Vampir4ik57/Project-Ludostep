\encoding UTF8
BEGIN;
LOCK TABLE user_routes IN ACCESS EXCLUSIVE MODE;
-- Preserve the published distance, including completed and paused journeys.
-- Do not reset credited_steps, daily watermarks or unlocked_points.
ALTER TABLE user_routes ADD COLUMN distance_cm BIGINT NOT NULL DEFAULT 0 CHECK (distance_cm >= 0);
UPDATE user_routes SET distance_cm = (progress_distance * 100000)::bigint;
COMMIT;
