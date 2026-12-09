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
