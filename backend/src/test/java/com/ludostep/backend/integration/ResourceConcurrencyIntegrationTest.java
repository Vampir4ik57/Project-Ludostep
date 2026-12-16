package com.ludostep.backend.integration;

import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import com.ludostep.backend.service.DailyStepsService;
import com.ludostep.backend.service.BonusService;
import com.ludostep.backend.service.ResourceService;
import java.time.LocalDate;
import java.util.UUID;
import java.util.concurrent.Callable;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.web.server.ResponseStatusException;
import static org.junit.jupiter.api.Assertions.*;

/** Separate committed transactions, unlike the rollback-only MockMvc tests. */
@SpringBootTest
@ActiveProfiles("test")
class ResourceConcurrencyIntegrationTest {
    @Autowired UserRepository users;
    @Autowired DailyStepsService steps;
    @Autowired ResourceService resources;
    @Autowired com.ludostep.backend.service.AchievementService achievements;
    @Autowired BonusService bonuses;
    @Autowired JdbcTemplate jdbc;
    private long userId;
    private static final LocalDate DATE = LocalDate.of(2025, 1, 1);

    @BeforeEach void createAccount() {
        String name = "resources-concurrency-" + UUID.randomUUID();
        User user = new User();
        user.setUsername("resource-test-" + UUID.randomUUID().toString().replace("-", ""));
        user.setDisplayName("Resource test");
        user.setEmail(name + "@example.com");
        user.setPasswordHash("test-hash");
        userId = users.saveAndFlush(user).getId();
    }

    @AfterEach void clean() {
        if (userId > 0) jdbc.update("DELETE FROM users WHERE id=?", userId);
    }

    private record Pair<T>(T first, T second) {}

    private <T> Pair<T> parallel(Callable<T> first, Callable<T> second) throws Exception {
        var executor = Executors.newFixedThreadPool(2);
        var ready = new CountDownLatch(2);
        var go = new CountDownLatch(1);
        try {
            var a = executor.submit(() -> {
                ready.countDown();
                if (!go.await(5, TimeUnit.SECONDS)) throw new IllegalStateException("Start timeout");
                return first.call();
            });
            var b = executor.submit(() -> {
                ready.countDown();
                if (!go.await(5, TimeUnit.SECONDS)) throw new IllegalStateException("Start timeout");
                return second.call();
            });
            assertTrue(ready.await(5, TimeUnit.SECONDS));
            go.countDown();
            return new Pair<>(a.get(20, TimeUnit.SECONDS), b.get(20, TimeUnit.SECONDS));
        } finally {
            go.countDown();
            executor.shutdownNow();
            executor.awaitTermination(25, TimeUnit.SECONDS);
        }
    }

    @Test void simultaneousUploadsCreditOnlyMaximumAndSeparateDays() throws Exception {
        parallel(() -> steps.sync(userId, DATE, 8500), () -> steps.sync(userId, DATE, 9000));
        parallel(() -> steps.sync(userId, DATE, 9500),
                () -> steps.sync(userId, DATE.plusDays(1), 250));
        var snapshot = resources.snapshot(userId);
        assertEquals(97, snapshot.balance());
        assertEquals(97, snapshot.earnTotal());
        assertEquals(95L, snapshot.days().getFirst().creditedResource());
        assertEquals(2L, snapshot.days().getLast().creditedResource());
    }

    @Autowired com.ludostep.backend.service.RouteService routes;

    @Test void concurrentRouteInitializationAndStepSyncCreditOnce() throws Exception {
        parallel(() -> { routes.snapshot(userId); return true; },
                () -> { steps.sync(userId, DATE, 12000); return true; });
        parallel(() -> steps.sync(userId, DATE, 13200), () -> steps.sync(userId, DATE, 14400));
        var s = routes.snapshot(userId);
        assertEquals(14400, s.routes().stream().filter(r -> r.selected()).findFirst().orElseThrow().creditedSteps());
        assertEquals(14400, s.days().getFirst().processedSteps());
        assertEquals(1L, jdbc.queryForObject("SELECT count(*) FROM user_routes WHERE user_id=? AND is_selected", Long.class, userId));
    }

    @Test void twoRetriesOfSameDebitSpendExactlyOnce() throws Exception {
        steps.sync(userId, DATE, 5000);
        UUID operation = UUID.randomUUID();
        parallel(() -> resources.spend(userId, 20, operation),
                () -> resources.spend(userId, 20, operation));
        assertEquals(30, resources.balance(userId).balance());
        assertEquals(20, resources.balance(userId).spentTotal());
        assertEquals(1L, jdbc.queryForObject("""
                SELECT count(*) FROM resource_transactions WHERE user_id=? AND transaction_type='spend'
                """, Long.class, userId));
    }

    @Test void competingDebitsCannotOverdrawBalance() throws Exception {
        steps.sync(userId, DATE, 1000);
        Callable<Boolean> attempt = () -> {
            try {
                resources.spend(userId, 7, UUID.randomUUID());
                return true;
            } catch (ResponseStatusException error) {
                assertEquals(HttpStatus.CONFLICT, error.getStatusCode());
                return false;
            }
        };
        var outcomes = parallel(attempt, attempt);
        assertNotEquals(outcomes.first(), outcomes.second());
        assertEquals(3, resources.balance(userId).balance());
        assertEquals(7, resources.balance(userId).spentTotal());
    }
    private long multiplier() {
        return bonuses.catalog().stream().filter(b -> b.code().equals("MULTIPLIER_20_1D"))
                .findFirst().orElseThrow().id();
    }

    @Test void concurrentActivationAndUploadCreditExactlyOnce() throws Exception {
        long bonus = multiplier();
        LocalDate today = bonuses.today();
        bonuses.grant(userId, bonus, 1);
        parallel(() -> { steps.sync(userId, today, 8550); return true; },
                () -> { bonuses.activate(userId, bonus, today, UUID.randomUUID()); return true; });
        assertEquals(171, resources.balance(userId).balance());
        assertEquals(1, bonuses.activations(userId).size());
        assertEquals(171L, resources.snapshot(userId).days().getFirst().creditedResource());
    }

    @Test void concurrentActivationRetriesConsumeOneBonus() throws Exception {
        long bonus = multiplier();
        LocalDate today = bonuses.today();
        bonuses.grant(userId, bonus, 2);
        UUID operation = UUID.randomUUID();
        var outcomes = parallel(() -> bonuses.activate(userId, bonus, today, operation),
                () -> bonuses.activate(userId, bonus, today, operation));
        assertEquals(outcomes.first().activation().id(), outcomes.second().activation().id());
        assertEquals(1, outcomes.second().remainingQuantity());
        assertEquals(1, bonuses.activations(userId).size());
    }

    @Test void competingActivationsCannotConsumeTwoBonusesForOneDay() throws Exception {
        long bonus = multiplier();
        LocalDate today = bonuses.today();
        bonuses.grant(userId, bonus, 2);
        Callable<Boolean> attempt = () -> {
            try {
                bonuses.activate(userId, bonus, today, UUID.randomUUID());
                return true;
            } catch (ResponseStatusException failure) {
                assertEquals(HttpStatus.CONFLICT, failure.getStatusCode());
                return false;
            }
        };
        var outcomes = parallel(attempt, attempt);
        assertNotEquals(outcomes.first(), outcomes.second());
        assertEquals(1, bonuses.activations(userId).size());
        assertEquals(1, jdbc.queryForObject("SELECT quantity FROM user_bonuses WHERE user_id=? AND bonuses_id=?",
                Integer.class, userId, bonus));
    }
    @Test void simultaneousAchievementClaimsPayOnce() throws Exception {
        steps.sync(userId, DATE, 100000);
        long before = resources.balance(userId).balance();
        long id = achievements.snapshot(userId).achievements().stream()
                .filter(a -> a.code().equals("STEPS_100K")).findFirst().orElseThrow().id();
        var result = parallel(() -> achievements.claim(userId, id), () -> achievements.claim(userId, id));
        assertNotEquals(result.first().replayed(), result.second().replayed());
        assertEquals(before + 100, resources.balance(userId).balance());
        assertEquals(1, achievements.snapshot(userId).claimedCount());
    }
}
