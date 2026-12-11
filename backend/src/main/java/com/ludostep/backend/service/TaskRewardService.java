package com.ludostep.backend.service;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.TemporalAdjusters;
import java.util.ArrayList;
import java.util.List;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

@Service
public class TaskRewardService {
    private static final int ACTIVE_MINUTES_GOAL = 20;
    private static final int STEPS_PER_ACTIVE_MINUTE = 91;

    private final JdbcTemplate jdbc;
    private final ResourceService resources;
    private final BonusService bonuses;
    private final ZoneId gameZone;
    private final int stepsPerKilometer;

    public TaskRewardService(
            JdbcTemplate jdbc,
            ResourceService resources,
            BonusService bonuses,
            @Value("${ludostep.game.zone:UTC}") String zone,
            @Value("${ludostep.tasks.steps-per-kilometer:1200}") int stepsPerKilometer) {
        if (stepsPerKilometer <= 0) {
            throw new IllegalArgumentException("Invalid task distance conversion");
        }
        this.jdbc = jdbc;
        this.resources = resources;
        this.bonuses = bonuses;
        this.gameZone = ZoneId.of(zone);
        this.stepsPerKilometer = stepsPerKilometer;
    }

    @Transactional(readOnly = true)
    public List<ClaimedTask> claims(long userId, LocalDate fromDate) {
        if (userId <= 0 || fromDate == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid claims request");
        }
        return jdbc.query("""
                SELECT task_code, period_start
                FROM task_reward_claims
                WHERE user_id=? AND period_start>=?
                ORDER BY period_start, task_code
                """, (rs, row) -> new ClaimedTask(
                rs.getString("task_code"),
                rs.getObject("period_start", LocalDate.class)), userId, fromDate);
    }

    /** Saves the goal for the current game day for later server-side evaluation. */
    @Transactional
    public void saveDailyGoal(long userId, int dailyGoal) {
        validateDailyGoal(userId, dailyGoal);
        LocalDate today = LocalDate.now(gameZone);
        jdbc.update("""
                INSERT INTO task_daily_goals(user_id, goal_date, daily_goal)
                VALUES (?, ?, ?)
                ON CONFLICT (user_id, goal_date) DO UPDATE
                SET daily_goal=EXCLUDED.daily_goal, updated_at=CURRENT_TIMESTAMP
                """, userId, today, dailyGoal);
    }

    /**
     * Manual claim. A player can claim only a task belonging to the active day
     * or active week, preserving the existing UI behaviour.
     */
    @Transactional
    public ClaimResult claim(long userId, String taskCode, LocalDate periodStart, int dailyGoal) {
        return claimInternal(userId, taskCode, periodStart, dailyGoal, false);
    }

    /**
     * Automatically collects completed tasks from periods that have expired.
     * The unique task/user/period key remains the final idempotency boundary.
     */
    @Transactional
    public List<AutoCollectedTask> collectExpired(long userId, int fallbackDailyGoal) {
        validateDailyGoal(userId, fallbackDailyGoal);

        LocalDate today = LocalDate.now(gameZone);
        LocalDate currentWeekStart = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
        AutoCollectionConfig config = autoCollectionConfig(today, currentWeekStart);
        List<AutoCollectedTask> collected = new ArrayList<>();

        List<LocalDate> expiredDays = jdbc.query("""
                SELECT DISTINCT step_date
                FROM daily_steps
                WHERE user_id=? AND step_date>=? AND step_date<?
                ORDER BY step_date
                """, (rs, row) -> rs.getObject(1, LocalDate.class),
                userId, config.dailyEnabledFrom(), today);

        for (LocalDate day : expiredDays) {
            int goal = dailyGoalForDate(userId, day, fallbackDailyGoal);
            collectIfComplete(collected, userId, "daily_goal", day, goal);
            collectIfComplete(collected, userId, "walking_time", day, goal);
            collectIfComplete(collected, userId, "short_route", day, goal);
        }

        List<LocalDate> expiredWeeks = jdbc.query("""
                SELECT DISTINCT date_trunc('week', step_date)::date
                FROM daily_steps
                WHERE user_id=? AND step_date>=? AND step_date<?
                ORDER BY 1
                """, (rs, row) -> rs.getObject(1, LocalDate.class),
                userId, config.weeklyEnabledFrom(), currentWeekStart);

        for (LocalDate weekStart : expiredWeeks) {
            collectIfComplete(collected, userId, "researcher", weekStart, fallbackDailyGoal);
            collectIfComplete(collected, userId, "consistency", weekStart, fallbackDailyGoal);
        }

        return List.copyOf(collected);
    }

    @Transactional(readOnly = true)
    public List<AutoCollectedTask> pendingAutoCollections(long userId) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid user");
        }
        return jdbc.query("""
                SELECT c.task_code, c.period_start, c.reward_type,
                       c.resource_amount, b.code AS bonus_code
                FROM task_reward_claims c
                LEFT JOIN bonuses b ON b.id=c.bonus_id
                WHERE c.user_id=?
                  AND c.claim_source='automatic'
                  AND c.notification_seen_at IS NULL
                ORDER BY c.period_start, c.task_code
                """, (rs, row) -> new AutoCollectedTask(
                rs.getString("task_code"),
                rs.getObject("period_start", LocalDate.class),
                rs.getString("reward_type"),
                rs.getObject("resource_amount", Long.class),
                rs.getString("bonus_code")), userId);
    }

    @Transactional
    public void acknowledgeAutoCollections(long userId) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid user");
        }
        jdbc.update("""
                UPDATE task_reward_claims
                SET notification_seen_at=CURRENT_TIMESTAMP
                WHERE user_id=? AND claim_source='automatic'
                  AND notification_seen_at IS NULL
                """, userId);
    }

    private void collectIfComplete(
            List<AutoCollectedTask> collected,
            long userId,
            String taskCode,
            LocalDate periodStart,
            int dailyGoal) {
        ClaimResult result = claimInternal(userId, taskCode, periodStart, dailyGoal, true);
        if (result != null && !result.alreadyClaimed()) {
            collected.add(new AutoCollectedTask(
                    result.taskCode(), result.periodStart(), result.rewardType(),
                    result.resourceAmount(), result.bonusCode()));
        }
    }

    /**
     * Core claim transaction shared by manual and automatic flows.
     * Lock order remains balance -> synchronized step data -> claim row -> reward.
     */
    private ClaimResult claimInternal(
            long userId,
            String taskCode,
            LocalDate periodStart,
            int dailyGoal,
            boolean automatic) {
        if (userId <= 0 || taskCode == null || periodStart == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid task claim");
        }
        boolean dailyTask = switch (taskCode) {
            case "daily_goal", "walking_time", "short_route" -> true;
            case "researcher", "consistency" -> false;
            default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Unknown task");
        };
        validateDailyGoal(userId, dailyGoal);

        // Serialize claims with step-sync writers and other economy operations.
        resources.lockBalance(userId);

        var previous = jdbc.query("""
                SELECT c.task_code, c.period_start, c.reward_type, c.resource_amount,
                       c.bonus_id, b.code AS bonus_code
                FROM task_reward_claims c
                LEFT JOIN bonuses b ON b.id=c.bonus_id
                WHERE c.user_id=? AND c.task_code=? AND c.period_start=?
                """, (rs, row) -> new ClaimData(
                userId,
                rs.getString("task_code"),
                rs.getObject("period_start", LocalDate.class),
                rs.getString("reward_type"),
                rs.getObject("resource_amount", Long.class),
                rs.getObject("bonus_id", Long.class),
                rs.getString("bonus_code")), userId, taskCode, periodStart);
        if (!previous.isEmpty()) {
            return automatic ? null : result(previous.getFirst(), true);
        }

        LocalDate today = LocalDate.now(gameZone);
        LocalDate currentWeekStart = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
        if (automatic) {
            boolean expired = dailyTask
                    ? periodStart.isBefore(today)
                    : periodStart.isBefore(currentWeekStart)
                            && periodStart.plusDays(6).isBefore(today);
            if (!expired) return null;
        } else {
            LocalDate expectedPeriod = dailyTask ? today : currentWeekStart;
            if (!periodStart.equals(expectedPeriod)) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "TASK_PERIOD_EXPIRED");
            }
        }

        RewardSpec reward;
        if (dailyTask) {
            int steps = stepsOn(userId, periodStart);
            reward = switch (taskCode) {
                case "daily_goal" -> {
                    if (!isCompleteOrSkip(steps >= dailyGoal, automatic)) yield null;
                    yield RewardSpec.resources(5);
                }
                case "walking_time" -> {
                    // Mirrors the mobile estimate: round(steps / 91) >= 20.
                    if (!isCompleteOrSkip(Math.round(steps / (double) STEPS_PER_ACTIVE_MINUTE)
                            >= ACTIVE_MINUTES_GOAL, automatic)) yield null;
                    yield RewardSpec.bonus("MULTIPLIER_15_1D");
                }
                case "short_route" -> {
                    if (!isCompleteOrSkip(steps >= stepsPerKilometer, automatic)) yield null;
                    yield RewardSpec.resources(8);
                }
                default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Unknown task");
            };
        } else {
            LocalDate weekEnd = periodStart.plusDays(6);
            LocalDate throughDate = automatic || today.isAfter(weekEnd) ? weekEnd : today;
            reward = switch (taskCode) {
                case "researcher" -> {
                    long totalSteps = weeklySteps(userId, periodStart, throughDate);
                    if (!isCompleteOrSkip(totalSteps >= (long) stepsPerKilometer * 25, automatic)) yield null;
                    yield RewardSpec.bonus("STREAK_FREEZE");
                }
                case "consistency" -> {
                    int completedDays = automatic
                            ? completedGoalDaysUsingSavedGoals(userId, periodStart, throughDate, dailyGoal)
                            : completedGoalDays(userId, periodStart, throughDate, dailyGoal);
                    if (!isCompleteOrSkip(completedDays >= 4, automatic)) yield null;
                    yield RewardSpec.resources(30);
                }
                default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Unknown task");
            };
        }

        if (reward == null) return null;

        Long bonusId = null;
        if (reward.bonusCode() != null) {
            var ids = jdbc.query("""
                    SELECT id FROM bonuses
                    WHERE code=? AND is_active
                    """, (rs, row) -> rs.getLong(1), reward.bonusCode());
            if (ids.isEmpty()) {
                throw new ResponseStatusException(
                        HttpStatus.SERVICE_UNAVAILABLE, "TASK_REWARD_CATALOG_MISSING");
            }
            bonusId = ids.getFirst();
        }

        jdbc.update("""
                INSERT INTO task_reward_claims(
                    user_id, task_code, period_start, reward_type, resource_amount,
                    bonus_id, claim_source
                )
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """, userId, taskCode, periodStart, reward.type(),
                reward.resourceAmount(), bonusId, automatic ? "automatic" : "manual");

        if ("resource".equals(reward.type())) {
            resources.grantTaskReward(userId, reward.resourceAmount());
        } else {
            bonuses.grant(userId, bonusId, 1);
        }

        ClaimData claimed = new ClaimData(
                userId, taskCode, periodStart, reward.type(), reward.resourceAmount(),
                bonusId, reward.bonusCode());
        return result(claimed, false);
    }

    private AutoCollectionConfig autoCollectionConfig(LocalDate today, LocalDate currentWeekStart) {
        return jdbc.query("""
                SELECT daily_enabled_from, weekly_enabled_from
                FROM task_reward_auto_collection_config
                WHERE singleton_key=1
                """, rs -> {
            if (!rs.next()) return new AutoCollectionConfig(today, currentWeekStart.plusWeeks(1));
            return new AutoCollectionConfig(
                    rs.getObject("daily_enabled_from", LocalDate.class),
                    rs.getObject("weekly_enabled_from", LocalDate.class));
        });
    }

    private int dailyGoalForDate(long userId, LocalDate date, int fallbackDailyGoal) {
        List<Integer> goals = jdbc.query("""
                SELECT daily_goal FROM task_daily_goals
                WHERE user_id=? AND goal_date=?
                """, (rs, row) -> rs.getInt(1), userId, date);
        return goals.isEmpty() ? fallbackDailyGoal : goals.getFirst();
    }

    private int stepsOn(long userId, LocalDate date) {
        return jdbc.queryForObject("""
                SELECT COALESCE((
                    SELECT step_count FROM daily_steps
                    WHERE user_id=? AND step_date=?
                ), 0)
                """, Integer.class, userId, date);
    }

    private long weeklySteps(long userId, LocalDate from, LocalDate to) {
        return jdbc.queryForObject("""
                SELECT COALESCE(SUM(step_count), 0)
                FROM daily_steps
                WHERE user_id=? AND step_date BETWEEN ? AND ?
                """, Long.class, userId, from, to);
    }

    private int completedGoalDays(long userId, LocalDate from, LocalDate to, int dailyGoal) {
        return jdbc.queryForObject("""
                SELECT COUNT(*)
                FROM daily_steps
                WHERE user_id=? AND step_date BETWEEN ? AND ? AND step_count>=?
                """, Integer.class, userId, from, to, dailyGoal);
    }

    private int completedGoalDaysUsingSavedGoals(
            long userId, LocalDate from, LocalDate to, int fallbackDailyGoal) {
        return jdbc.queryForObject("""
                SELECT COUNT(*)
                FROM daily_steps s
                LEFT JOIN task_daily_goals g
                  ON g.user_id=s.user_id AND g.goal_date=s.step_date
                WHERE s.user_id=? AND s.step_date BETWEEN ? AND ?
                  AND s.step_count>=COALESCE(g.daily_goal, ?)
                """, Integer.class, userId, from, to, fallbackDailyGoal);
    }

    private void validateDailyGoal(long userId, int dailyGoal) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid user");
        }
        if (dailyGoal < 5_000 || dailyGoal > 15_000 || dailyGoal % 500 != 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid daily goal");
        }
    }

    private static boolean isCompleteOrSkip(boolean complete, boolean automatic) {
        if (complete) return true;
        if (automatic) return false;
        throw new ResponseStatusException(HttpStatus.CONFLICT, "TASK_NOT_COMPLETED");
    }

    private ClaimResult result(ClaimData claim, boolean alreadyClaimed) {
        long balance = resources.balance(claim.userId()).balance();
        return new ClaimResult(
                claim.taskCode(),
                claim.periodStart(),
                claim.rewardType(),
                claim.resourceAmount(),
                claim.bonusCode(),
                alreadyClaimed,
                balance);
    }

    private record RewardSpec(String type, Long resourceAmount, String bonusCode) {
        static RewardSpec resources(long amount) {
            return new RewardSpec("resource", amount, null);
        }

        static RewardSpec bonus(String code) {
            return new RewardSpec("bonus", null, code);
        }
    }

    private record ClaimData(
            long userId,
            String taskCode,
            LocalDate periodStart,
            String rewardType,
            Long resourceAmount,
            Long bonusId,
            String bonusCode) {
    }

    private record AutoCollectionConfig(LocalDate dailyEnabledFrom, LocalDate weeklyEnabledFrom) {}

    public record ClaimedTask(String taskCode, LocalDate periodStart) {}

    public record ClaimResult(
            String taskCode,
            LocalDate periodStart,
            String rewardType,
            Long resourceAmount,
            String bonusCode,
            boolean alreadyClaimed,
            long resourceBalance) {}

    public record AutoCollectedTask(
            String taskCode,
            LocalDate periodStart,
            String rewardType,
            Long resourceAmount,
            String bonusCode) {}
}
