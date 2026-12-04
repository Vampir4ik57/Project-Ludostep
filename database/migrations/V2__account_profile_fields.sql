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
