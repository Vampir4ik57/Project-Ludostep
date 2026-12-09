package com.ludostep.backend.service;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.temporal.TemporalAdjusters;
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

    /**
     * Validates progress against server-synchronized daily_steps and grants the
     * reward in the same transaction as the unique claim record.
     *
     * Economy lock order is preserved: resources balance first, then step data,
     * followed by the task claim and the reward mutation.
     */
    @Transactional
    public ClaimResult claim(long userId, String taskCode, LocalDate periodStart, int dailyGoal) {
        if (userId <= 0 || taskCode == null || periodStart == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid task claim");
        }
        boolean dailyTask = switch (taskCode) {
            case "daily_goal", "walking_time", "short_route" -> true;
            case "researcher", "consistency" -> false;
            default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Unknown task");
        };

        // Serialize claims and step-sync writers for this account.
        resources.lockBalance(userId);

        // A retry after a lost response must not be rejected just because the
        // game day has since changed.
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
            return result(previous.getFirst(), true);
        }

        LocalDate today = LocalDate.now(gameZone);
        LocalDate expectedPeriod = dailyTask
                ? today
                : today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY));
        if (!periodStart.equals(expectedPeriod)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "TASK_PERIOD_EXPIRED");
        }
        if (dailyGoal < 5_000 || dailyGoal > 15_000 || dailyGoal % 500 != 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid daily goal");
        }

        RewardSpec reward;
        if (dailyTask) {
            int steps = stepsOn(userId, today);
            reward = switch (taskCode) {
                case "daily_goal" -> {
                    requireComplete(steps >= dailyGoal);
                    yield RewardSpec.resources(5);
                }
                case "walking_time" -> {
                    // Mirrors the mobile estimate: round(steps / 91) >= 20.
                    requireComplete(Math.round(steps / (double) STEPS_PER_ACTIVE_MINUTE)
                            >= ACTIVE_MINUTES_GOAL);
                    yield RewardSpec.bonus("MULTIPLIER_15_1D");
                }
                case "short_route" -> {
                    requireComplete(steps >= stepsPerKilometer);
                    yield RewardSpec.resources(8);
                }
                default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Unknown task");
            };
        } else {
            LocalDate weekEnd = periodStart.plusDays(6);
            LocalDate throughDate = today.isBefore(weekEnd) ? today : weekEnd;
            reward = switch (taskCode) {
                case "researcher" -> {
                    long totalSteps = weeklySteps(userId, periodStart, throughDate);
                    requireComplete(totalSteps >= (long) stepsPerKilometer * 25);
                    yield RewardSpec.bonus("STREAK_FREEZE");
                }
                case "consistency" -> {
                    int completedDays = completedGoalDays(
                            userId, periodStart, throughDate, dailyGoal);
                    requireComplete(completedDays >= 4);
                    yield RewardSpec.resources(30);
                }
                default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Unknown task");
            };
        }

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
                    user_id, task_code, period_start, reward_type, resource_amount, bonus_id
                )
                VALUES (?, ?, ?, ?, ?, ?)
                """, userId, taskCode, periodStart, reward.type(),
                reward.resourceAmount(), bonusId);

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

    private static void requireComplete(boolean complete) {
        if (!complete) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "TASK_NOT_COMPLETED");
        }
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

    public record ClaimedTask(String taskCode, LocalDate periodStart) {}

    public record ClaimResult(
            String taskCode,
            LocalDate periodStart,
            String rewardType,
            Long resourceAmount,
            String bonusCode,
            boolean alreadyClaimed,
            long resourceBalance) {}
}
