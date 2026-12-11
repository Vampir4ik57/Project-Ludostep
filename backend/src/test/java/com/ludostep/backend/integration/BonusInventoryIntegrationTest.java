package com.ludostep.backend.integration;

import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import com.ludostep.backend.service.BonusService;
import com.ludostep.backend.service.DailyStepsService;
import com.ludostep.backend.service.ResourceService;
import java.time.LocalDate;
import java.util.UUID;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties = "ludostep.dev-mode=true")
@AutoConfigureMockMvc
@ActiveProfiles("test")
@Transactional
class BonusInventoryIntegrationTest {
    @Autowired UserRepository users;
    @Autowired BonusService bonuses;
    @Autowired ResourceService resources;
    @Autowired DailyStepsService steps;
    @Autowired MockMvc mvc;
    @Autowired JdbcTemplate jdbc;
    private long userId;
    private LocalDate today;

    private long account() {
        User user = new User();
        user.setUsername("bonus-test-" + UUID.randomUUID().toString().replace("-", ""));
        user.setDisplayName("Bonus test");
        user.setEmail(UUID.randomUUID() + "@example.com");
        user.setPasswordHash("test-hash");
        return users.saveAndFlush(user).getId();
    }

    @BeforeEach void setup() { userId = account(); today = bonuses.today(); }

    private long bonus(String code) {
        return bonuses.catalog().stream().filter(b -> b.code().equals(code)).findFirst().orElseThrow().id();
    }
    private int quantity(long user, long bonus) {
        return bonuses.inventory(user).bonuses().stream().filter(b -> b.bonus().id() == bonus)
                .findFirst().orElseThrow().quantity();
    }

    @Autowired com.ludostep.backend.service.DeveloperService developer;

    @Test void developerAdjustmentsAreAtomicAndIdempotent() {
        UUID op = UUID.randomUUID();
        long other = account(), bonus = bonus("STREAK_FREEZE");
        developer.adjust(userId, null, 100, op);
        developer.adjust(userId, null, 100, op);
        developer.adjust(userId, null, -30, UUID.randomUUID());
        assertEquals(70, resources.balance(userId).balance());
        assertEquals(0, resources.balance(other).balance());
        assertThrows(ResponseStatusException.class,
                () -> developer.adjust(userId, null, -71, UUID.randomUUID()));
        assertThrows(ResponseStatusException.class,
                () -> developer.adjust(userId, bonus, 1, op));
        UUID grant = UUID.randomUUID();
        developer.adjust(userId, bonus, 3, grant);
        developer.adjust(userId, bonus, 3, grant);
        developer.adjust(userId, bonus, -1, UUID.randomUUID());
        assertEquals(2, quantity(userId, bonus));
        assertEquals(0, quantity(other, bonus));
        assertThrows(ResponseStatusException.class,
                () -> developer.adjust(userId, bonus, -3, UUID.randomUUID()));
        assertEquals(2, quantity(userId, bonus));
    }

    @Test void developerAdjustmentsCoverAllBonusTypesAndDoNotCancelActivations() {
        for (var bonus : bonuses.catalog()) {
            developer.adjust(userId, bonus.id(), 2, UUID.randomUUID());
            developer.adjust(userId, bonus.id(), -1, UUID.randomUUID());
            assertEquals(1, quantity(userId, bonus.id()));
        }
        long bonus = bonus("MULTIPLIER_15_1D");
        bonuses.activate(userId, bonus, today, UUID.randomUUID());
        developer.adjust(userId, bonus, 1, UUID.randomUUID());
        developer.adjust(userId, bonus, -1, UUID.randomUUID());
        assertEquals(1, bonuses.activations(userId).size());
        assertEquals(0, quantity(userId, bonus));
    }

    @Test void developerResourceAdjustmentsDoNotChangeDailyStepAccrual() {
        steps.sync(userId, today, 1000);
        developer.adjust(userId, null, 100, UUID.randomUUID());
        developer.adjust(userId, null, -30, UUID.randomUUID());
        steps.sync(userId, today, 1100);
        var balance = resources.balance(userId);
        assertEquals(81, balance.balance());
        assertEquals(111, balance.earnTotal());
        assertEquals(30, balance.spentTotal());
        assertEquals(11L, resources.snapshot(userId).days().getFirst().creditedResource());
        assertEquals(2, jdbc.queryForObject("SELECT COUNT(*) FROM resource_transactions " +
                "WHERE user_id=? AND transaction_type='adjustment'", Integer.class, userId));
    }

    @Test void developerEndpointRequiresOwnerAndCsrf() throws Exception {
        String path = "/api/users/" + userId + "/developer/adjust";
        String body = "{\"delta\":50,\"operationId\":\"" + UUID.randomUUID() + "\"}";
        mvc.perform(post(path).with(user(Long.toString(account()))).with(csrf())
                .contentType("application/json").content(body)).andExpect(status().isForbidden());
        mvc.perform(post(path).with(user(Long.toString(userId)))
                .contentType("application/json").content(body)).andExpect(status().isForbidden());
        mvc.perform(post(path).with(user(Long.toString(userId))).with(csrf())
                .contentType("application/json").content(body)).andExpect(status().isOk());
        assertEquals(50, resources.balance(userId).balance());
    }

    @Test void catalogAndZeroQuantities() {
        var catalog = bonuses.catalog();
        assertEquals(9, catalog.size());
        record Expected(int days, int effect, String rarity) {}
        var expected = java.util.Map.of(
                "MULTIPLIER_15_1D", new Expected(1, 150, "Обычный"),
                "MULTIPLIER_15_2D", new Expected(2, 150, "Редкий"),
                "MULTIPLIER_15_3D", new Expected(3, 150, "Эпический"),
                "MULTIPLIER_15_3D_LEGENDARY", new Expected(3, 150, "Легендарный"),
                "MULTIPLIER_20_1D_COMMON", new Expected(1, 200, "Обычный"),
                "MULTIPLIER_20_1D", new Expected(1, 200, "Редкий"),
                "MULTIPLIER_20_2D", new Expected(2, 200, "Эпический"),
                "MULTIPLIER_20_3D", new Expected(3, 200, "Легендарный"),
                "STREAK_FREEZE", new Expected(1, 100, "Редкий"));
        assertEquals(expected, catalog.stream().collect(java.util.stream.Collectors.toMap(
                BonusService.Bonus::code,
                bonus -> new Expected(bonus.durationDays(), bonus.effectHundredths(), bonus.rarity()))));
        assertEquals(9, bonuses.inventory(userId).bonuses().size());
        assertTrue(bonuses.inventory(userId).bonuses().stream().allMatch(b -> b.quantity() == 0));
    }

    @Test void internalGrantDoesNotAffectOtherAccount() {
        long other = account(), bonus = bonus("MULTIPLIER_15_1D");
        bonuses.grant(userId, bonus, 2);
        bonuses.grant(userId, bonus, 1);
        assertEquals(3, quantity(userId, bonus));
        assertEquals(0, quantity(other, bonus));
    }

    @Test void todayCreditsRetroactivelyEvenAfterSpending() {
        long bonus = bonus("MULTIPLIER_15_1D");
        bonuses.grant(userId, bonus, 2);
        steps.sync(userId, today, 8550);
        resources.spend(userId, 85, UUID.randomUUID());
        UUID op = UUID.randomUUID();
        var result = bonuses.activate(userId, bonus, today, op);
        assertEquals(43, result.resourceSnapshot().balance());
        assertEquals(128, result.resourceSnapshot().earnTotal());
        assertEquals(1, result.remainingQuantity());
        assertEquals(result.activation().id(), bonuses.activate(userId, bonus, today, op).activation().id());
        assertEquals(1, quantity(userId, bonus));
        assertEquals(43, resources.balance(userId).balance());
        steps.sync(userId, today, 9000);
        assertEquals(50, resources.balance(userId).balance());
        assertEquals(135L, resources.snapshot(userId).days().getFirst().creditedResource());
    }

    @Test void futureScheduleVisibleWithoutStepsAndAppliedWhenUploaded() {
        long bonus = bonus("MULTIPLIER_20_3D");
        bonuses.grant(userId, bonus, 1);
        var result = bonuses.activate(userId, bonus, today.plusDays(1), UUID.randomUUID());
        assertEquals(today.plusDays(3), result.activation().endDate());
        assertTrue(result.resourceSnapshot().days().isEmpty());
        assertEquals(3, result.resourceSnapshot().multipliers().size());
        assertTrue(result.resourceSnapshot().multipliers().stream().allMatch(d -> d.multiplierHundredths() == 200));
        assertTrue(result.resourceSnapshot().version() > 0);
        steps.sync(userId, today, 99);
        steps.sync(userId, today.plusDays(1), 50);
        assertEquals(1, resources.balance(userId).balance());
        assertEquals(200, resources.snapshot(userId).days().getLast().multiplierHundredths());
    }

    @Test void previewRejectsOverlapAndFreezeWithoutConsuming() {
        long first = bonus("MULTIPLIER_20_2D"), second = bonus("MULTIPLIER_15_1D"), freeze = bonus("STREAK_FREEZE");
        bonuses.grant(userId, first, 1);
        bonuses.grant(userId, second, 1);
        bonuses.grant(userId, freeze, 1);
        assertTrue(bonuses.preview(userId, first, today).canActivate());
        bonuses.activate(userId, first, today, UUID.randomUUID());
        assertEquals("OVERLAPPING_PERIOD", bonuses.preview(userId, second, today.plusDays(1)).reason());
        assertEquals("UNSUPPORTED_BONUS", bonuses.preview(userId, freeze, today).reason());
        assertEquals("INSUFFICIENT_BONUSES", bonuses.preview(userId, first, today).reason());
        assertEquals(1, quantity(userId, second));
        assertEquals(1, quantity(userId, freeze));
    }

    @Test void overlappingActivationRejected() {
        long bonus = bonus("MULTIPLIER_20_2D");
        bonuses.grant(userId, bonus, 2);
        bonuses.activate(userId, bonus, today, UUID.randomUUID());
        var failure = assertThrows(ResponseStatusException.class,
                () -> bonuses.activate(userId, bonus, today.plusDays(1), UUID.randomUUID()));
        assertEquals(HttpStatus.CONFLICT, failure.getStatusCode());
        assertEquals(1, quantity(userId, bonus));
        assertEquals(1, bonuses.activations(userId).size());
    }

    @Test void invalidDateAndOperationReuseRejected() {
        long bonus = bonus("MULTIPLIER_15_1D");
        bonuses.grant(userId, bonus, 2);
        UUID operation = UUID.randomUUID();
        assertEquals(HttpStatus.BAD_REQUEST, assertThrows(ResponseStatusException.class,
                () -> bonuses.preview(userId, bonus, today.minusDays(1))).getStatusCode());
        assertEquals(HttpStatus.BAD_REQUEST, assertThrows(ResponseStatusException.class,
                () -> bonuses.preview(userId, bonus, today.plusDays(2))).getStatusCode());
        bonuses.activate(userId, bonus, today, operation);
        assertEquals(HttpStatus.CONFLICT, assertThrows(ResponseStatusException.class,
                () -> bonuses.activate(userId, bonus, today.plusDays(1), operation)).getStatusCode());
    }

    @Test void adjacentPeriodsAllowedAndRemainInHistory() {
        long bonus = bonus("MULTIPLIER_15_1D");
        bonuses.grant(userId, bonus, 2);
        bonuses.activate(userId, bonus, today, UUID.randomUUID());
        bonuses.activate(userId, bonus, today.plusDays(1), UUID.randomUUID());
        assertEquals(2, bonuses.activations(userId).size());
        assertEquals(0, quantity(userId, bonus));
    }

    @Test void lateUploadUsesHistoricalMultiplierAndRetrySurvivesMidnight() {
        long bonus = bonus("MULTIPLIER_20_1D");
        LocalDate historical = today.minusDays(4);
        UUID op = UUID.randomUUID();
        // A past committed activation, as if the server clock had advanced four days.
        jdbc.update("""
                INSERT INTO bonus_activations(user_id,bonus_id,operation_id,start_date,end_date,multiplier)
                VALUES (?,?,?,?,?,2)
                """, userId, bonus, op, historical, historical);
        steps.sync(userId, historical, 8550);
        steps.sync(userId, historical.plusDays(1), 100);
        assertEquals(172, resources.balance(userId).balance());
        var retry = bonuses.activate(userId, bonus, historical, op);
        assertEquals(historical, retry.activation().startDate());
        assertEquals(0, retry.remainingQuantity());
        assertEquals(172, retry.resourceSnapshot().balance());
    }

    @Test void activationIncludesEarlyTomorrowUpload() {
        long bonus = bonus("MULTIPLIER_20_1D");
        LocalDate tomorrow = today.plusDays(1);
        bonuses.grant(userId, bonus, 1);
        steps.sync(userId, tomorrow, 8550);
        assertEquals(85, resources.balance(userId).balance());
        assertEquals(171, bonuses.activate(userId, bonus, tomorrow, UUID.randomUUID()).resourceSnapshot().balance());
    }

    @Test void endpointsRequireOwnerAndCsrfAndReturnSnapshot() throws Exception {
        long bonus = bonus("MULTIPLIER_20_1D"), other = account();
        bonuses.grant(userId, bonus, 1);
        String base = "/api/users/" + userId + "/bonuses";
        String body = "{\"startDate\":\"" + today + "\",\"operationId\":\"" + UUID.randomUUID() + "\"}";
        mvc.perform(get("/api/bonuses")).andExpect(status().isUnauthorized());
        mvc.perform(get("/api/bonuses").with(user(Long.toString(userId))))
                .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(9));
        mvc.perform(get(base).with(user(Long.toString(other)))).andExpect(status().isForbidden());
        mvc.perform(get(base).with(user(Long.toString(userId))))
                .andExpect(status().isOk()).andExpect(jsonPath("$.bonuses.length()").value(9));
        mvc.perform(post(base + "/" + bonus + "/activate").with(user(Long.toString(userId)))
                .contentType("application/json").content(body)).andExpect(status().isForbidden());
        mvc.perform(post(base + "/" + bonus + "/activate").with(user(Long.toString(other))).with(csrf())
                .contentType("application/json").content(body)).andExpect(status().isForbidden());
        mvc.perform(post(base + "/" + bonus + "/activate").with(user(Long.toString(userId))).with(csrf())
                .contentType("application/json").content("{}")).andExpect(status().isBadRequest());
        mvc.perform(post(base + "/" + bonus + "/preview").with(user(Long.toString(userId))).with(csrf())
                .contentType("application/json").content("{\"startDate\":\"" + today + "\"}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.canActivate").value(true));
        mvc.perform(post(base + "/" + bonus + "/activate").with(user(Long.toString(userId))).with(csrf())
                .contentType("application/json").content(body)).andExpect(status().isOk())
                .andExpect(jsonPath("$.remainingQuantity").value(0))
                .andExpect(jsonPath("$.resourceSnapshot.multipliers[0].multiplierHundredths").value(200));
        mvc.perform(get(base + "/activations").with(user(Long.toString(userId))))
                .andExpect(status().isOk()).andExpect(jsonPath("$.length()").value(1));
    }
}
