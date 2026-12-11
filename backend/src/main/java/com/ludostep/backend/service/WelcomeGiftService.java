package com.ludostep.backend.service;

import java.time.Instant;
import java.util.List;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

@Service
public class WelcomeGiftService {
    public static final long GIFT_AMOUNT = 200L;

    private final JdbcTemplate jdbc;
    private final ResourceService resources;

    public WelcomeGiftService(JdbcTemplate jdbc, ResourceService resources) {
        this.jdbc = jdbc;
        this.resources = resources;
    }

    /** Called only from the new-account registration transaction. */
    @Transactional
    public void grantToNewUser(long userId) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid user");
        }

        // Keep the same economy lock order as step synchronization and rewards.
        resources.lockBalance(userId);
        int inserted = jdbc.update("""
                INSERT INTO welcome_gifts(user_id, resource_amount)
                VALUES (?, ?)
                ON CONFLICT (user_id) DO NOTHING
                """, userId, GIFT_AMOUNT);

        // The unique user_id is the idempotency boundary. A retry cannot grant twice.
        if (inserted == 1) {
            resources.grantTaskReward(userId, GIFT_AMOUNT);
        }
    }

    @Transactional(readOnly = true)
    public WelcomeGiftStatus status(long userId) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid user");
        }
        List<WelcomeGiftStatus> rows = jdbc.query("""
                SELECT resource_amount, granted_at, acknowledged_at
                FROM welcome_gifts
                WHERE user_id = ?
                """, (rs, row) -> new WelcomeGiftStatus(
                rs.getObject("acknowledged_at", java.time.OffsetDateTime.class) == null,
                rs.getLong("resource_amount"),
                rs.getObject("granted_at", java.time.OffsetDateTime.class).toInstant()), userId);

        return rows.isEmpty() ? new WelcomeGiftStatus(false, 0L, null) : rows.getFirst();
    }

    @Transactional
    public void acknowledge(long userId) {
        if (userId <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid user");
        }
        jdbc.update("""
                UPDATE welcome_gifts
                SET acknowledged_at = COALESCE(acknowledged_at, CURRENT_TIMESTAMP)
                WHERE user_id = ?
                """, userId);
    }

    public record WelcomeGiftStatus(boolean eligible, long amount, Instant grantedAt) {}
}
