\encoding UTF8

BEGIN;

-- Server-authoritative daily streak state. The first request for an existing
-- account starts tracking from the preceding game day; old history is not
-- silently converted into streak progress.
CREATE TABLE IF NOT EXISTS user_streaks (
    user_id BIGINT PRIMARY KEY
        REFERENCES users(id) ON DELETE CASCADE,

    current_streak INTEGER NOT NULL DEFAULT 0
        CHECK (current_streak >= 0),
    longest_streak INTEGER NOT NULL DEFAULT 0
        CHECK (longest_streak >= current_streak),
    last_processed_date DATE NOT NULL,

    -- Kept pending until the player chooses to spend freezes or start over.
    pending_missed_days INTEGER NOT NULL DEFAULT 0
        CHECK (pending_missed_days >= 0),
    pending_completed_days INTEGER NOT NULL DEFAULT 0
        CHECK (pending_completed_days >= 0),
    pending_trailing_streak INTEGER NOT NULL DEFAULT 0
        CHECK (pending_trailing_streak >= 0),
    pending_through_date DATE,

    -- Insufficient-freezes notice is acknowledged only after it is shown.
    reset_notice_pending BOOLEAN NOT NULL DEFAULT FALSE,
    reset_notice_streak INTEGER,
    reset_notice_missed_days INTEGER,
    reset_notice_freezes_available INTEGER,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT ck_user_streak_pending_gap CHECK (
        (pending_missed_days = 0
            AND pending_completed_days = 0
            AND pending_trailing_streak = 0
            AND pending_through_date IS NULL)
        OR
        (pending_missed_days > 0
            AND pending_through_date IS NOT NULL)
    ),
    CONSTRAINT ck_user_streak_reset_notice CHECK (
        (reset_notice_pending
            AND reset_notice_streak IS NOT NULL
            AND reset_notice_streak >= 0
            AND reset_notice_missed_days IS NOT NULL
            AND reset_notice_missed_days > 0
            AND reset_notice_freezes_available IS NOT NULL
            AND reset_notice_freezes_available >= 0)
        OR
        (NOT reset_notice_pending
            AND reset_notice_streak IS NULL
            AND reset_notice_missed_days IS NULL
            AND reset_notice_freezes_available IS NULL)
    )
);

COMMIT;
