package com.ludostep.backend.integration;

import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import com.ludostep.backend.service.AchievementService;
import com.ludostep.backend.service.ResourceService;
import com.ludostep.backend.service.DailyStepsService;
import com.ludostep.backend.service.WheelService;
import java.time.LocalDate;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
@Transactional
class AchievementIntegrationTest {
    @Autowired UserRepository users;
    @Autowired AchievementService achievements;
    @Autowired ResourceService resources;
    @Autowired DailyStepsService steps;
    @Autowired WheelService wheel;
    @Autowired JdbcTemplate jdbc;
    @Autowired MockMvc mvc;
    private long userId;
    private static final LocalDate DATE = LocalDate.of(2025, 1, 1);

    private long account() {
        User user = new User();
        user.setUsername("test-" + UUID.randomUUID());
        user.setDisplayName("Achievement test");
        user.setEmail(UUID.randomUUID() + "@example.com");
        user.setPasswordHash("test-hash");
        return users.saveAndFlush(user).getId();
    }
    @BeforeEach void setup() { userId = account(); }
    private AchievementService.Achievement entry(String code) {
        return achievements.snapshot(userId).achievements().stream()
                .filter(a -> a.code().equals(code)).findFirst().orElseThrow();
    }

    @Test void catalogAndInitialState() {
        var snapshot = achievements.snapshot(userId);
        assertEquals(15, snapshot.totalCount());
        assertEquals(0, snapshot.claimedCount());
        assertEquals(9400, snapshot.achievements().stream().mapToLong(AchievementService.Achievement::rewardAmount).sum());
        assertTrue(snapshot.achievements().stream().allMatch(a -> "LOCKED".equals(a.status())));
        assertEquals(3, snapshot.achievements().stream().filter(a -> "MAIN_QUESTS".equals(a.category())
                && "GOLD".equals(a.tier()) && a.rewardAmount() == 1000).count());
    }

    @Test void historicalStepsThresholdAndIdempotentClaim() {
        steps.sync(userId, DATE, 99999);
        assertEquals("LOCKED", entry("STEPS_100K").status());
        steps.sync(userId, DATE.plusDays(1), 1);
        steps.sync(userId, DATE, 99999);
        assertEquals(100000, achievements.snapshot(userId).progress().steps());
        var available = entry("STEPS_100K");
        assertEquals("AVAILABLE", available.status());
        long before = resources.balance(userId).balance();
        var first = achievements.claim(userId, available.id());
        assertFalse(first.replayed());
        assertEquals(before + 100, first.resourceSnapshot().balance());
        assertEquals(1, first.snapshot().claimedCount());
        // Rebalancing after payout must not change the recorded reward.
        jdbc.update("UPDATE reward_catalog SET resource_amount=200 WHERE id=(SELECT reward_id FROM achievements WHERE id=?)", available.id());
        var replay = achievements.claim(userId, available.id());
        assertTrue(replay.replayed());
        assertEquals(100, replay.achievement().rewardAmount());
        assertEquals(before + 100, replay.resourceSnapshot().balance());
        assertEquals(1L, jdbc.queryForObject("SELECT COUNT(*) FROM user_achievements WHERE user_id=? AND reward_claimed_at IS NOT NULL", Long.class, userId));
        assertEquals(0, achievements.snapshot(account()).claimedCount());
    }

    @Test void streakAndTaskCountersUseConfirmedHistory() {
        jdbc.update("INSERT INTO user_streaks(user_id,current_streak,longest_streak,last_processed_date) VALUES (?,0,35,?)", userId, DATE);
        assertEquals(35, achievements.snapshot(userId).longestStreak());
        assertEquals("AVAILABLE", entry("STREAK_30").status());
        assertEquals("LOCKED", entry("STREAK_100").status());
        for (String code : new String[]{"daily_goal", "walking_time", "short_route", "consistency"}) {
            jdbc.update("INSERT INTO task_reward_claims(user_id,task_code,period_start,reward_type,resource_amount) VALUES (?,?,?,'resource',1)", userId, code, DATE);
        }
        var snapshot = achievements.snapshot(userId);
        assertEquals(4, snapshot.progress().tasks());
        assertEquals(new AchievementService.DailyTasks(1,1,1), snapshot.dailyTasks());
    }

    @Test void onlyCompletedMainRoutesCountAndAllAreGold() {
        for (String type : new String[]{"main", "main", "secondary"}) {
            long route = jdbc.queryForObject("INSERT INTO routes(name,route_type,total_distance) VALUES ('Test',?,1) RETURNING id", Long.class, type);
            jdbc.update("INSERT INTO user_routes(user_id,route_id,status) VALUES (?,?,'completed')", userId, route);
        }
        long incomplete = jdbc.queryForObject("INSERT INTO routes(name,route_type,total_distance) VALUES ('Test','main',1) RETURNING id", Long.class);
        jdbc.update("INSERT INTO user_routes(user_id,route_id,status) VALUES (?,?,'in_progress')", userId, incomplete);
        assertEquals(2, achievements.snapshot(userId).progress().mainQuests());
        assertEquals("AVAILABLE", entry("MAIN_ROUTE_1").status());
        assertEquals("AVAILABLE", entry("MAIN_ROUTE_2").status());
        assertEquals("LOCKED", entry("MAIN_ROUTE_3").status());
        assertEquals(1000, achievements.claim(userId, entry("MAIN_ROUTE_2").id()).achievement().rewardAmount());
    }

    @Test void compensatedSpinAndReplayCountOnce() {
        long cost = wheel.info(userId).spinCost();
        resources.grantWheelReward(userId, cost, UUID.randomUUID());
        jdbc.update("UPDATE wheel_prize_categories SET weight=CASE WHEN code='route' THEN 100 ELSE 0 END");
        UUID op = UUID.randomUUID();
        wheel.spin(userId, op);
        wheel.completedSpin(userId, op);
        wheel.spin(userId, op);
        jdbc.update("INSERT INTO wheel_spins(user_id,wheel_id,cost_paid,spin_status) SELECT ?,id,0,'failed' FROM wheels WHERE code='ADVENTURE'", userId);
        assertEquals(1, achievements.snapshot(userId).progress().wheelSpins());
    }

    @Test void apiRequiresOwnerAndCsrfAndRejectsLockedClaim() throws Exception {
        String path = "/api/users/" + userId + "/achievements";
        String claim = path + "/" + entry("STEPS_100K").id() + "/claim";
        mvc.perform(get(path)).andExpect(status().isUnauthorized());
        mvc.perform(get(path).with(user(Long.toString(account())))).andExpect(status().isForbidden());
        mvc.perform(get(path).with(user(Long.toString(userId))))
                .andExpect(status().isOk()).andExpect(jsonPath("$.totalCount").value(15));
        mvc.perform(post(claim).with(user(Long.toString(userId)))).andExpect(status().isForbidden());
        mvc.perform(post(claim).with(user(Long.toString(account()))).with(csrf())).andExpect(status().isForbidden());
        mvc.perform(post(claim).with(user(Long.toString(userId))).with(csrf())).andExpect(status().isConflict());
        assertEquals(0, resources.balance(userId).balance());
    }
}
