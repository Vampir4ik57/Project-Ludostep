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
