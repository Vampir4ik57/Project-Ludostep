package com.ludostep.backend.service;

import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

/**
 * Server-authoritative daily streak state.
 *
 * A streak day is counted when the synchronized daily total reaches the user's
 * daily goal. One STREAK_FREEZE protects one missed calendar day. Missed days
 * are resolved together when the player next opens the app: either all gaps
 * are covered atomically, or the active streak is reset.
 */
@Service
public class StreakService {
    private static final String FREEZE_CODE = "STREAK_FREEZE";

    private final JdbcTemplate jdbc;
    private final ResourceService resources;
    private final ZoneId gameZone;

    public StreakService(
            JdbcTemplate jdbc,
            ResourceService resources,
            @Value("${ludostep.game.zone:UTC}") String zone) {
        this.jdbc = jdbc;
        this.resources = resources;
        this.gameZone = ZoneId.of(zone);
    }

    public LocalDate today() {
        return LocalDate.now(gameZone);
    }

    /**
     * Returns the persisted streak counters for the profile without processing
     * calendar days or changing pending restore/reset decisions.
     */
    @Transactional(readOnly = true)
    public StreakSummary summary(long userId) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid user");
        }

        List<Map<String, Object>> rows = jdbc.queryForList("""
                SELECT current_streak, longest_streak
                FROM user_streaks
                WHERE user_id = ?
                """, userId);

        if (rows.isEmpty()) {
            return new StreakSummary(0, 0);
        }

        Map<String, Object> row = rows.get(0);
        int currentStreak = ((Number) row.get("current_streak")).intValue();
        int longestStreak = ((Number) row.get("longest_streak")).intValue();
        return new StreakSummary(currentStreak, longestStreak);
    }

    /**
     * Processes all finished calendar days through yesterday, then today if
     * today's synchronized step total already meets the goal.
     */
    @Transactional
    public StreakStatus check(long userId, int dailyGoal) {
        validate(userId, dailyGoal);
        resources.lockBalance(userId);

        LocalDate today = today();
        LocalDate yesterday = today.minusDays(1);
        ensureRow(userId, yesterday);
        StreakRow row = lockRow(userId);

        // A reset message is acknowledged explicitly by the client. Keep it
        // stable across retries/restarts rather than silently losing the event.
        if (row.resetNoticePending()) {
            return resetNotice(row, today);
        }

        // A restore decision may survive app closure or a lost HTTP response.
        // Never summarize the same pending interval again: its pre-gap days
        // have already been folded into current_streak.
        if (row.pendingMissedDays() > 0 && row.pendingThroughDate() != null) {
            int available = availableFreezes(userId);
            if (available < row.pendingMissedDays()) {
                return resetPendingAfterFreezeShortage(row, today, available);
            }
            return restoreRequired(
                    row,
                    row.lastProcessedDate().plusDays(1),
                    row.pendingThroughDate(),
                    available,
                    today);
        }

        LocalDate from = row.lastProcessedDate().plusDays(1);
        if (!from.isAfter(yesterday)) {
            DaySummary summary = summarize(userId, from, yesterday, dailyGoal);
            boolean hadActiveStreak = row.currentStreak() > 0;

            // If there was an active streak before this interval, every missed
            // date threatens it. If there was no active streak, only a gap
            // AFTER the first completed day can break a newly formed streak.
            int missedDaysToProtect = hadActiveStreak
                    ? summary.missedDays()
                    : summary.missedDaysAfterFirstCompleted();

            if (missedDaysToProtect > 0) {
                int completedBeforeGap = hadActiveStreak
                        ? summary.completedBeforeFirstMiss()
                        : summary.completedBeforeFirstMissAfterStart();
                int completedAfterGap = hadActiveStreak
                        ? summary.completedDays() - completedBeforeGap
                        : summary.completedAfterFirstRelevantMiss();
                int streakAtGap = row.currentStreak() + completedBeforeGap;
                LocalDate firstRelevantMiss = hadActiveStreak
                        ? summary.firstMissedDate()
                        : summary.firstMissAfterFirstCompleted();
                int available = availableFreezes(userId);

                if (available >= missedDaysToProtect) {
                    // Commit the successful prefix before the first gap now.
                    // The pending choice then only needs to add successful
                    // days after the gap if the player spends freezes.
                    jdbc.update("""
                            UPDATE user_streaks
                            SET current_streak=?,
                                longest_streak=GREATEST(longest_streak, ?),
                                pending_missed_days=?, pending_completed_days=?,
                                pending_trailing_streak=?, pending_through_date=?,
                                updated_at=CURRENT_TIMESTAMP
                            WHERE user_id=?
                            """, streakAtGap, streakAtGap, missedDaysToProtect,
                            completedAfterGap, summary.trailingCompletedDays(), yesterday, userId);
                    return restoreRequired(
                            lockRow(userId), firstRelevantMiss, yesterday, available, today);
                }

                // Not enough freezes: reset the broken streak automatically.
                // A consecutive run after the last missed day is already a new
                // streak and is retained; no remaining freezes are consumed.
                int newStreak = summary.trailingCompletedDays();
                jdbc.update("""
                        UPDATE user_streaks
                        SET current_streak=?,
                            longest_streak=GREATEST(longest_streak, ?, ?),
                            last_processed_date=?, pending_missed_days=0,
                            pending_completed_days=0, pending_trailing_streak=0,
                            pending_through_date=NULL,
                            reset_notice_pending=TRUE,
                            reset_notice_streak=?, reset_notice_missed_days=?,
                            reset_notice_freezes_available=?,
                            updated_at=CURRENT_TIMESTAMP
                        WHERE user_id=?
                        """, newStreak, streakAtGap, newStreak, yesterday,
                        streakAtGap, missedDaysToProtect, available, userId);
                return resetNotice(lockRow(userId), today);
            }

            // No break in an active streak: every elapsed day was completed.
            // With no active streak, leading missed days are irrelevant; the
            // new streak begins at the first successful day in this interval.
            int nextStreak = hadActiveStreak
                    ? row.currentStreak() + summary.elapsedDays()
                    : summary.trailingCompletedDays();
            jdbc.update("""
                    UPDATE user_streaks
                    SET current_streak=?, longest_streak=GREATEST(longest_streak, ?),
                        last_processed_date=?, pending_missed_days=0,
                        pending_completed_days=0, pending_trailing_streak=0,
                        pending_through_date=NULL, updated_at=CURRENT_TIMESTAMP
                    WHERE user_id=?
                    """, nextStreak, nextStreak, yesterday, userId);
            row = lockRow(userId);
        }

        // Today is not considered missed until it becomes yesterday. If the
        // goal is reached now, record it once and immediately extend the streak.
        row = processTodayIfComplete(userId, row, today, dailyGoal);
        return active(row, today, availableFreezes(userId));
    }

    /**
     * Resolves the pending gap. A restore consumes exactly one freeze per
     * missed day. Choosing a new streak consumes nothing.
     */
    @Transactional
    public StreakStatus resolve(long userId, int dailyGoal, String decision) {
        validate(userId, dailyGoal);
        if (!"restore".equals(decision) && !"reset".equals(decision)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid streak decision");
        }
        resources.lockBalance(userId);
        ensureRow(userId, today().minusDays(1));
        StreakRow row = lockRow(userId);

        if (row.resetNoticePending()) {
            return resetNotice(row, today());
        }
        if (row.pendingMissedDays() <= 0 || row.pendingThroughDate() == null) {
            // Idempotent retry: re-read the authoritative state instead of
            // applying a stale decision to a gap that is no longer pending.
            return check(userId, dailyGoal);
        }

        if ("restore".equals(decision)) {
            int available = availableFreezes(userId);
            if (available < row.pendingMissedDays()
                    || !consumeFreezes(userId, row.pendingMissedDays())) {
                return resetPendingAfterFreezeShortage(row, today(), availableFreezes(userId));
            }
        }

        int nextStreak = "restore".equals(decision)
                ? row.currentStreak() + row.pendingCompletedDays()
                : row.pendingTrailingStreak();
        jdbc.update("""
                UPDATE user_streaks
                SET current_streak=?, longest_streak=GREATEST(longest_streak, ?),
                    last_processed_date=?, pending_missed_days=0,
                    pending_completed_days=0, pending_trailing_streak=0,
                    pending_through_date=NULL, updated_at=CURRENT_TIMESTAMP
                WHERE user_id=?
                """, nextStreak, nextStreak, row.pendingThroughDate(), userId);

        // More days may have elapsed while the decision was pending. Process
        // those days before counting today, so a second gap cannot be skipped.
        return check(userId, dailyGoal);
    }

    /** Marks the one-time insufficient-freezes notice as seen. */
    @Transactional
    public StreakStatus acknowledgeResetNotice(long userId, int dailyGoal) {
        validate(userId, dailyGoal);
        resources.lockBalance(userId);
        ensureRow(userId, today().minusDays(1));
        StreakRow row = lockRow(userId);
        if (row.resetNoticePending()) {
            jdbc.update("""
                    UPDATE user_streaks
                    SET reset_notice_pending=FALSE, reset_notice_streak=NULL,
                        reset_notice_missed_days=NULL, reset_notice_freezes_available=NULL,
                        updated_at=CURRENT_TIMESTAMP
                    WHERE user_id=?
                    """, userId);
            // Reconcile any further days that passed while the reset notice was
            // waiting for acknowledgement. The reset event itself is now seen.
        }
        return check(userId, dailyGoal);
    }

    private StreakStatus resetPendingAfterFreezeShortage(
            StreakRow row, LocalDate today, int available) {
        int newStreak = row.pendingTrailingStreak();
        int previousStreak = row.currentStreak();
        int missedDays = row.pendingMissedDays();
        LocalDate through = row.pendingThroughDate();
        jdbc.update("""
                UPDATE user_streaks
                SET current_streak=?,
                    longest_streak=GREATEST(longest_streak, ?, ?),
                    last_processed_date=?, pending_missed_days=0,
                    pending_completed_days=0, pending_trailing_streak=0,
                    pending_through_date=NULL, reset_notice_pending=TRUE,
                    reset_notice_streak=?, reset_notice_missed_days=?,
                    reset_notice_freezes_available=?, updated_at=CURRENT_TIMESTAMP
                WHERE user_id=?
                """, newStreak, previousStreak, newStreak, through,
                previousStreak, missedDays, available, row.userId());
        return resetNotice(lockRow(row.userId()), today);
    }

    private void validate(long userId, int dailyGoal) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid user");
        }
        if (dailyGoal < 5_000 || dailyGoal > 15_000 || dailyGoal % 500 != 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid daily goal");
        }
    }

    private void ensureRow(long userId, LocalDate yesterday) {
        // Existing users start tracking from the first check after this feature
        // is installed. We intentionally do not reinterpret historical steps as
        // streak progress.
        jdbc.update("""
                INSERT INTO user_streaks(user_id, last_processed_date)
                VALUES (?, ?)
                ON CONFLICT (user_id) DO NOTHING
                """, userId, yesterday);
    }

    private StreakRow lockRow(long userId) {
        return jdbc.queryForObject("""
                SELECT current_streak, longest_streak, last_processed_date,
                       pending_missed_days, pending_completed_days,
                       pending_trailing_streak, pending_through_date,
                       reset_notice_pending, reset_notice_streak,
                       reset_notice_missed_days, reset_notice_freezes_available
                FROM user_streaks
                WHERE user_id=?
                FOR UPDATE
                """, (rs, row) -> new StreakRow(
                userId,
                rs.getInt("current_streak"),
                rs.getInt("longest_streak"),
                rs.getObject("last_processed_date", LocalDate.class),
                rs.getInt("pending_missed_days"),
                rs.getInt("pending_completed_days"),
                rs.getInt("pending_trailing_streak"),
                rs.getObject("pending_through_date", LocalDate.class),
                rs.getBoolean("reset_notice_pending"),
                (Integer) rs.getObject("reset_notice_streak"),
                (Integer) rs.getObject("reset_notice_missed_days"),
                (Integer) rs.getObject("reset_notice_freezes_available")), userId);
    }

    private DaySummary summarize(long userId, LocalDate from, LocalDate through, int dailyGoal) {
        Map<LocalDate, Integer> counts = new HashMap<>();
        jdbc.query("""
                SELECT step_date, step_count
                FROM daily_steps
                WHERE user_id=? AND step_date BETWEEN ? AND ?
                """, rs -> {
            counts.put(
                    rs.getObject("step_date", LocalDate.class),
                    rs.getInt("step_count")
            );
        }, userId, from, through);
        return summarizeDays(from, through, counts, dailyGoal);
    }

    static DaySummary summarizeDays(
            LocalDate from, LocalDate through, Map<LocalDate, Integer> counts, int dailyGoal) {
        int elapsed = Math.toIntExact(ChronoUnit.DAYS.between(from, through) + 1);
        int missed = 0;
        int completed = 0;
        int trailing = 0;
        int missedAfterFirstCompleted = 0;
        int completedBeforeFirstMiss = 0;
        int completedBeforeFirstMissAfterStart = 0;
        int completedAfterFirstRelevantMiss = 0;
        LocalDate firstMissedDate = null;
        LocalDate firstMissAfterFirstCompleted = null;
        boolean firstCompletedSeen = false;

        for (LocalDate day = from; !day.isAfter(through); day = day.plusDays(1)) {
            if (counts.getOrDefault(day, 0) >= dailyGoal) {
                completed++;
                trailing++;
                if (firstMissedDate == null) {
                    completedBeforeFirstMiss++;
                }
                firstCompletedSeen = true;
                if (firstMissAfterFirstCompleted == null) {
                    completedBeforeFirstMissAfterStart++;
                } else {
                    completedAfterFirstRelevantMiss++;
                }
            } else {
                missed++;
                trailing = 0;
                if (firstMissedDate == null) {
                    firstMissedDate = day;
                }
                if (firstCompletedSeen) {
                    missedAfterFirstCompleted++;
                    if (firstMissAfterFirstCompleted == null) {
                        firstMissAfterFirstCompleted = day;
                    }
                }
            }
        }
        return new DaySummary(
                elapsed,
                missed,
                completed,
                trailing,
                missedAfterFirstCompleted,
                completedBeforeFirstMiss,
                completedBeforeFirstMissAfterStart,
                completedAfterFirstRelevantMiss,
                firstMissedDate,
                firstMissAfterFirstCompleted);
    }

    private StreakRow processTodayIfComplete(long userId, StreakRow row, LocalDate today, int dailyGoal) {
        if (row.lastProcessedDate().isBefore(today) && stepsOn(userId, today) >= dailyGoal) {
            int next = row.currentStreak() + 1;
            jdbc.update("""
                    UPDATE user_streaks
                    SET current_streak=?, longest_streak=GREATEST(longest_streak, ?),
                        last_processed_date=?, updated_at=CURRENT_TIMESTAMP
                    WHERE user_id=?
                    """, next, next, today, userId);
            return lockRow(userId);
        }
        return row;
    }

    private int stepsOn(long userId, LocalDate date) {
        return jdbc.queryForObject("""
                SELECT COALESCE((SELECT step_count FROM daily_steps
                    WHERE user_id=? AND step_date=?), 0)
                """, Integer.class, userId, date);
    }

    private int availableFreezes(long userId) {
        return jdbc.queryForObject("""
                SELECT COALESCE((
                    SELECT ub.quantity
                    FROM user_bonuses ub
                    JOIN bonuses b ON b.id=ub.bonuses_id
                    WHERE ub.user_id=? AND b.code=? AND b.is_active
                ), 0)
                """, Integer.class, userId, FREEZE_CODE);
    }

    private boolean consumeFreezes(long userId, int count) {
        if (count <= 0) return true;
        int changed = jdbc.update("""
                UPDATE user_bonuses
                SET quantity=quantity-?
                WHERE user_id=? AND bonuses_id=(
                    SELECT id FROM bonuses WHERE code=? AND is_active
                ) AND quantity>=?
                """, count, userId, FREEZE_CODE, count);
        return changed == 1;
    }

    private StreakStatus active(StreakRow row, LocalDate today, int available) {
        return new StreakStatus("ACTIVE", row.currentStreak(), row.longestStreak(),
                0, 0, available, 0, row.currentStreak(), null, null, today, gameZone.getId());
    }

    private StreakStatus restoreRequired(
            StreakRow row, LocalDate from, LocalDate through, int available, LocalDate today) {
        return new StreakStatus("RESTORE_REQUIRED", row.currentStreak(), row.longestStreak(),
                row.pendingMissedDays(), row.pendingMissedDays(), available,
                row.currentStreak(), row.currentStreak() + row.pendingCompletedDays() + 1,
                from, through, today, gameZone.getId());
    }

    private StreakStatus resetNotice(StreakRow row, LocalDate today) {
        return new StreakStatus("RESET_NOTICE", row.currentStreak(), row.longestStreak(),
                row.resetNoticeMissedDays() == null ? 0 : row.resetNoticeMissedDays(),
                row.resetNoticeMissedDays() == null ? 0 : row.resetNoticeMissedDays(),
                row.resetNoticeFreezesAvailable() == null ? 0 : row.resetNoticeFreezesAvailable(),
                row.resetNoticeStreak() == null ? 0 : row.resetNoticeStreak(),
                row.currentStreak(), null, row.lastProcessedDate(), today, gameZone.getId());
    }

    private record StreakRow(
            long userId,
            int currentStreak,
            int longestStreak,
            LocalDate lastProcessedDate,
            int pendingMissedDays,
            int pendingCompletedDays,
            int pendingTrailingStreak,
            LocalDate pendingThroughDate,
            boolean resetNoticePending,
            Integer resetNoticeStreak,
            Integer resetNoticeMissedDays,
            Integer resetNoticeFreezesAvailable) {}

    record DaySummary(
            int elapsedDays,
            int missedDays,
            int completedDays,
            int trailingCompletedDays,
            int missedDaysAfterFirstCompleted,
            int completedBeforeFirstMiss,
            int completedBeforeFirstMissAfterStart,
            int completedAfterFirstRelevantMiss,
            LocalDate firstMissedDate,
            LocalDate firstMissAfterFirstCompleted) {}

    public record StreakSummary(
            int currentStreak,
            int longestStreak) {}

    public record StreakStatus(
            String status,
            int currentStreak,
            int longestStreak,
            int missedDays,
            int requiredFreezes,
            int availableFreezes,
            int previousStreak,
            int preservedStreakAfterToday,
            LocalDate missedFromDate,
            LocalDate missedThroughDate,
            LocalDate serverDate,
            String gameZone) {}
}
