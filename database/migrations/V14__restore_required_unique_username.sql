-- Restore the intended account contract after legacy V9 removed username:
-- username is required/unique; display_name is optional and may be non-unique.
-- Forward-only and non-destructive: existing users, balances and relationships remain.

BEGIN;

ALTER TABLE public.users
    ADD COLUMN IF NOT EXISTS username VARCHAR(50);

ALTER TABLE public.users
    ADD COLUMN IF NOT EXISTS display_name VARCHAR(50);

-- Preserve valid usernames (including their display casing). For legacy
-- email-only accounts, derive a stable login from display_name or the email
-- prefix. Resolve case-insensitive duplicates by adding
-- the user's id; no user rows are deleted or merged.
DO $$
DECLARE
    user_row RECORD;
    base_name TEXT;
    candidate TEXT;
    suffix_counter INTEGER;
BEGIN
    FOR user_row IN
        SELECT id, username, display_name, email
        FROM public.users
        ORDER BY id
    LOOP
        candidate := NULLIF(BTRIM(REGEXP_REPLACE(
            BTRIM(COALESCE(user_row.username, '')),
            '[^[:alnum:]_.-]+', '_', 'g'
        ), '._-'), '');

        IF candidate IS NULL THEN
            base_name := LOWER(REGEXP_REPLACE(
                COALESCE(
                    NULLIF(BTRIM(user_row.display_name), ''),
                    NULLIF(SPLIT_PART(COALESCE(user_row.email, ''), '@', 1), ''),
                    'player'
                ),
                '[^[:alnum:]_.-]+', '_', 'g'
            ));
            base_name := BTRIM(base_name, '._-');
            IF base_name IS NULL OR base_name = '' THEN
                base_name := 'player';
            END IF;
            candidate := LEFT(base_name, 50);
        ELSE
            base_name := candidate;
        END IF;

        -- Enforce case-insensitive uniqueness even if an old exact-case index
        -- allowed two logins differing only by letter case.
        IF EXISTS (
            SELECT 1 FROM public.users other_user
            WHERE other_user.id <> user_row.id
              AND LOWER(other_user.username) = LOWER(candidate)
        ) THEN
            candidate := LEFT(base_name, GREATEST(1, 49 - LENGTH(user_row.id::TEXT)))
                         || '_' || user_row.id::TEXT;
        END IF;

        suffix_counter := 0;
        WHILE EXISTS (
            SELECT 1 FROM public.users other_user
            WHERE other_user.id <> user_row.id
              AND LOWER(other_user.username) = LOWER(candidate)
        ) LOOP
            suffix_counter := suffix_counter + 1;
            candidate := LEFT(base_name, GREATEST(1, 48 - LENGTH(user_row.id::TEXT) - LENGTH(suffix_counter::TEXT)))
                         || '_' || user_row.id::TEXT || '_' || suffix_counter::TEXT;
        END LOOP;

        UPDATE public.users
        SET username = candidate
        WHERE id = user_row.id;
    END LOOP;
END $$;

ALTER TABLE public.users
    ALTER COLUMN username SET NOT NULL;

ALTER TABLE public.users
    ALTER COLUMN display_name DROP NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS ux_users_username_ci
    ON public.users (LOWER(username));

COMMIT;
