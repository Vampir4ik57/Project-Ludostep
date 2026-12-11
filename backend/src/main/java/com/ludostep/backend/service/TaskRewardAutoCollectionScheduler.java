package com.ludostep.backend.service;

import java.util.List;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

/** Periodically collects expired task rewards even when a player does not open the app. */
@Component
public class TaskRewardAutoCollectionScheduler {
    private static final Logger log = LoggerFactory.getLogger(TaskRewardAutoCollectionScheduler.class);
    private static final int FALLBACK_DAILY_GOAL = 10_000;

    private final JdbcTemplate jdbc;
    private final TaskRewardService rewards;
    private final boolean enabled;

    public TaskRewardAutoCollectionScheduler(
            JdbcTemplate jdbc,
            TaskRewardService rewards,
            @Value("${ludostep.tasks.auto-collection.enabled:true}") boolean enabled) {
        this.jdbc = jdbc;
        this.rewards = rewards;
        this.enabled = enabled;
    }

    @Scheduled(fixedDelayString = "${ludostep.tasks.auto-collection.interval-ms:600000}")
    public void collectExpiredForAllPlayers() {
        if (!enabled) return;

        List<Long> userIds;
        try {
            userIds = jdbc.queryForList("SELECT DISTINCT user_id FROM daily_steps", Long.class);
        } catch (Exception error) {
            // V13 must be applied before this feature is enabled. A transient DB
            // failure should not stop the rest of the Spring application.
            log.warn("Task auto-collection player scan failed: {}", error.getMessage());
            return;
        }

        for (Long userId : userIds) {
            try {
                var collected = rewards.collectExpired(userId, FALLBACK_DAILY_GOAL);
                if (!collected.isEmpty()) {
                    log.info("Automatically collected {} task reward(s) for user {}",
                            collected.size(), userId);
                }
            } catch (Exception error) {
                log.warn("Task auto-collection failed for user {}: {}", userId, error.getMessage());
            }
        }
    }
}
