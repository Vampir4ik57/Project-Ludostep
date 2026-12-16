package com.ludostep.backend.integration;

import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import com.ludostep.backend.service.ResourceService;
import com.ludostep.backend.service.ProfileCosmeticsService;
import com.ludostep.backend.service.WheelService;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;
import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest
@ActiveProfiles("test")
@Transactional
class WheelRefundIntegrationTest {
    @Autowired UserRepository users;
    @Autowired ResourceService resources;
    @Autowired WheelService wheel;
    @Autowired ProfileCosmeticsService cosmetics;
    @Autowired JdbcTemplate jdbc;

    private long account() {
        User user = new User();
        user.setUsername("test-" + UUID.randomUUID());
        user.setDisplayName("Wheel test");
        user.setEmail(UUID.randomUUID() + "@example.com");
        user.setPasswordHash("test-hash");
        return users.saveAndFlush(user).getId();
    }

    @Test void routeRefundAndReplayAreAtomicAndAccountScoped() {
        long userId = account();
        long otherId = account();
        long cost = wheel.info(userId).spinCost();
        resources.grantWheelReward(userId, cost, UUID.randomUUID());
        // Force route deterministically; the surrounding test transaction rolls back odds.
        jdbc.update("UPDATE wheel_prize_categories SET weight = CASE WHEN code = 'route' THEN 100 ELSE 0 END");
        UUID op = UUID.randomUUID();
        var first = wheel.spin(userId, op);
        assertEquals("ROUTE_REFUND", first.rewardCode());
        assertEquals(cost, first.rewardAmount().longValue());
        assertEquals(cost, first.resourceBalance());
        // Even after the entire balance has been spent, lookup/replay must work.
        resources.spend(userId, cost, UUID.randomUUID());
        var lookup = wheel.completedSpin(userId, op);
        assertTrue(lookup.replayed());
        assertEquals(first.spinId(), lookup.spinId());
        assertEquals(0, lookup.resourceBalance());
        assertEquals(first.spinId(), wheel.spin(userId, op).spinId());
        assertEquals(0, resources.balance(userId).balance());
        assertEquals(1, jdbc.queryForObject("SELECT COUNT(*) FROM wheel_spins WHERE user_id = ? AND operation_id = ?", Integer.class, userId, op));
        assertThrows(ResponseStatusException.class, () -> wheel.completedSpin(otherId, op));
    }
    @Test void updatingOneCosmeticSlotDoesNotOverwriteAnother() {
        long userId = account();
        long frame = jdbc.queryForObject("SELECT id FROM items WHERE code='WHEEL_FRAME_EMERALD_VINE'", Long.class);
        long title = jdbc.queryForObject("SELECT id FROM items WHERE code='TITLE_LUCKY'", Long.class);
        jdbc.update("INSERT INTO user_inventory(user_id, item_id, quantity) VALUES (?, ?, 1), (?, ?, 1)",
                userId, frame, userId, title);
        cosmetics.updateSlot(userId, "title", title);
        var selected = cosmetics.updateSlot(userId, "frame", frame);
        assertEquals(frame, selected.selectedFrameItemId().longValue());
        assertEquals(title, selected.selectedTitleItemId().longValue());
        var cleared = cosmetics.updateSlot(userId, "frame", null);
        assertNull(cleared.selectedFrameItemId());
        assertEquals(title, cleared.selectedTitleItemId().longValue());
        assertThrows(ResponseStatusException.class, () -> cosmetics.updateSlot(account(), "title", title));
    }
}
