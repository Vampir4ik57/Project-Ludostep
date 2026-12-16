package com.ludostep.backend.service;

import java.time.OffsetDateTime;
import java.util.List;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

@Service
public class AchievementService {
    private final JdbcTemplate jdbc;
    private final ResourceService resources;
    private final RouteService routes;

    public AchievementService(JdbcTemplate jdbc, ResourceService resources, RouteService routes) {
        this.jdbc = jdbc;
        this.resources = resources;
        this.routes = routes;
    }

    @Transactional
    public Snapshot snapshot(long userId) {
        routes.reconcile(userId);
        return readSnapshot(userId);
    }

    // All counters are derived from authoritative rows, never from client input.
    private Snapshot readSnapshot(long userId) {
        var counters = jdbc.query("""
                SELECT
                    (SELECT COALESCE(SUM(step_count), 0) FROM daily_steps WHERE user_id=u.id) AS steps,
                    COALESCE(s.longest_streak, 0) AS streak,
                    (SELECT COUNT(*) FROM task_reward_claims WHERE user_id=u.id) AS tasks,
                    (SELECT COUNT(*) FROM task_reward_claims WHERE user_id=u.id AND task_code='daily_goal') AS daily_goal,
                    (SELECT COUNT(*) FROM task_reward_claims WHERE user_id=u.id AND task_code='walking_time') AS walking_time,
                    (SELECT COUNT(*) FROM task_reward_claims WHERE user_id=u.id AND task_code='short_route') AS short_route,
                    (SELECT COUNT(*) FROM wheel_spins WHERE user_id=u.id AND spin_status='completed') AS wheel_spins,
                    (SELECT COUNT(*) FROM user_routes ur JOIN routes r ON r.id=ur.route_id
                        WHERE ur.user_id=u.id AND ur.status='completed' AND r.route_type='main') AS main_routes
                FROM users u LEFT JOIN user_streaks s ON s.user_id=u.id WHERE u.id=?
                """, (rs, row) -> new Counters(
                new Progress(rs.getLong("steps"), rs.getLong("streak"), rs.getLong("tasks"),
                        rs.getLong("wheel_spins"), rs.getLong("main_routes")),
                new DailyTasks(rs.getLong("daily_goal"), rs.getLong("walking_time"), rs.getLong("short_route"))), userId);
        if (counters.isEmpty()) throw new ResponseStatusException(HttpStatus.NOT_FOUND, "USER_NOT_FOUND");
        Counters counter = counters.getFirst();
        List<Achievement> entries = jdbc.query("""
                SELECT a.id, a.code, a.name, a.description, a.icon_url, a.achievement_type,
                       a.tier, a.target_value, r.resource_amount, ua.reward_claimed_at,
                       ua.claimed_resource_amount
                FROM achievements a JOIN reward_catalog r ON r.id=a.reward_id
                LEFT JOIN user_achievements ua ON ua.achievement_id=a.id AND ua.user_id=?
                WHERE a.is_active AND a.code IS NOT NULL AND r.reward_type='resource'
                ORDER BY CASE a.achievement_type WHEN 'STEPS' THEN 1 WHEN 'STREAK' THEN 2
                    WHEN 'TASKS' THEN 3 WHEN 'WHEEL_SPINS' THEN 4 WHEN 'MAIN_QUESTS' THEN 5 ELSE 6 END,
                    a.target_value, a.id
                """, (rs, row) -> {
            String category = rs.getString("achievement_type");
            long current = counter.progress().forCategory(category);
            long target = rs.getBigDecimal("target_value").longValueExact();
            OffsetDateTime claimed = rs.getObject("reward_claimed_at", OffsetDateTime.class);
            Long paid = rs.getObject("claimed_resource_amount", Long.class);
            long amount = paid == null ? rs.getLong("resource_amount") : paid;
            String status = claimed != null ? "CLAIMED" : current >= target ? "AVAILABLE" : "LOCKED";
            return new Achievement(rs.getLong("id"), rs.getString("code"), rs.getString("name"),
                    rs.getString("description"), rs.getString("icon_url"), category, rs.getString("tier"),
                    target, current, amount, status, claimed);
        }, userId);
        int claimedCount = (int) entries.stream().filter(a -> "CLAIMED".equals(a.status())).count();
        return new Snapshot(counter.progress().streak(), counter.dailyTasks(), claimedCount,
                entries.size(), counter.progress(), List.copyOf(entries));
    }

    @Transactional
    public ClaimResult claim(long userId, long achievementId) {
        if (achievementId <= 0) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "INVALID_ACHIEVEMENT_ID");
        // Same lock order as step sync, task claims, streaks and wheel. A concurrent
        // claim waits here and reads the committed claim before deciding to pay.
        resources.lockBalance(userId);
        routes.reconcile(userId);
        Achievement entry = readSnapshot(userId).achievements().stream()
                .filter(a -> a.id() == achievementId).findFirst()
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "ACHIEVEMENT_NOT_FOUND"));
        boolean replayed = "CLAIMED".equals(entry.status());
        if (!replayed) {
            if (!"AVAILABLE".equals(entry.status())) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "ACHIEVEMENT_LOCKED");
            }
            // The unique user/achievement row is the idempotency boundary.
            int changed = jdbc.update("""
                    INSERT INTO user_achievements(user_id, achievement_id, current_value,
                        unlocked_at, reward_claimed_at, claimed_resource_amount)
                    VALUES (?, ?, ?, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP, ?)
                    ON CONFLICT (user_id, achievement_id) DO UPDATE SET
                        current_value=EXCLUDED.current_value,
                        unlocked_at=COALESCE(user_achievements.unlocked_at, EXCLUDED.unlocked_at),
                        reward_claimed_at=EXCLUDED.reward_claimed_at,
                        claimed_resource_amount=EXCLUDED.claimed_resource_amount
                    WHERE user_achievements.reward_claimed_at IS NULL
                    """, userId, achievementId, entry.currentValue(), entry.rewardAmount());
            if (changed != 1) throw new IllegalStateException("Achievement claim was concurrently modified");
            resources.grantAchievementReward(userId, entry.rewardAmount());
        }
        Snapshot snapshot = readSnapshot(userId);
        Achievement claimed = snapshot.achievements().stream().filter(a -> a.id() == achievementId)
                .findFirst().orElseThrow();
        return new ClaimResult(claimed, replayed, snapshot, resources.snapshot(userId));
    }

    private record Counters(Progress progress, DailyTasks dailyTasks) {}
    public record DailyTasks(long dailyGoal, long walkingTime, long shortRoute) {}
    public record Progress(long steps, long streak, long tasks, long wheelSpins, long mainQuests) {
        long forCategory(String category) {
            return switch (category) {
                case "STEPS" -> steps;
                case "STREAK" -> streak;
                case "TASKS" -> tasks;
                case "WHEEL_SPINS" -> wheelSpins;
                case "MAIN_QUESTS" -> mainQuests;
                default -> throw new IllegalStateException("Unknown achievement category: " + category);
            };
        }
    }
    public record Achievement(long id, String code, String name, String description, String iconUrl,
            String category, String tier, long targetValue, long currentValue, long rewardAmount,
            String status, OffsetDateTime rewardClaimedAt) {}
    public record Snapshot(long longestStreak, DailyTasks dailyTasks, int claimedCount, int totalCount,
            Progress progress, List<Achievement> achievements) {}
    public record ClaimResult(Achievement achievement, boolean replayed, Snapshot snapshot,
            ResourceService.Snapshot resourceSnapshot) {}
}
