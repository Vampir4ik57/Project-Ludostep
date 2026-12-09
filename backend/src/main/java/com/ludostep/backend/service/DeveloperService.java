package com.ludostep.backend.service;

import java.util.UUID;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

@Service
public class DeveloperService {
    private final JdbcTemplate jdbc;
    private final ResourceService resources;
    private final BonusService bonuses;

    public DeveloperService(JdbcTemplate jdbc, ResourceService resources, BonusService bonuses) {
        this.jdbc = jdbc;
        this.resources = resources;
        this.bonuses = bonuses;
    }

    @Transactional
    public void adjust(long userId, Long bonusId, int delta, UUID operationId) {
        if (userId <= 0 || delta == 0 || Math.abs((long) delta) > 1_000_000_000L ||
                operationId == null || (bonusId != null && bonusId <= 0)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid adjustment");
        }
        long balance = resources.lockBalance(userId);
        String kind = bonusId == null ? "resource" : "bonus";
        var previous = jdbc.query("""
                SELECT kind, bonus_id, delta FROM developer_adjustments
                WHERE user_id=? AND operation_id=?
                """, (rs, row) -> new Operation(rs.getString(1), rs.getObject(2, Long.class), rs.getInt(3)),
                userId, operationId);
        if (!previous.isEmpty()) {
            if (!previous.getFirst().equals(new Operation(kind, bonusId, delta))) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Operation ID already used");
            }
            return;
        }
        if (bonusId == null) {
            if (delta < 0 && balance < -(long) delta) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Insufficient resources");
            }
            jdbc.update("""
                    UPDATE resources SET amount=amount+?, earn_total=earn_total+?,
                        spent_total=spent_total+?, resource_version=resource_version+1
                    WHERE user_id=?
                    """, delta, Math.max(delta, 0), Math.max(-delta, 0), userId);
            jdbc.update("""
                    INSERT INTO resource_transactions(user_id, amount, transaction_type, operation_id)
                    VALUES (?, ?, 'adjustment', ?)
                    """, userId, Math.abs(delta), operationId);
        } else {
            if (bonuses.catalog().stream().noneMatch(b -> b.id() == bonusId.longValue())) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Bonus not found or inactive");
            }
            int quantity = jdbc.queryForObject("""
                    SELECT COALESCE((SELECT quantity FROM user_bonuses
                    WHERE user_id=? AND bonuses_id=?),0)
                    """, Integer.class, userId, bonusId);
            long next = (long) quantity + delta;
            if (next < 0 || next > Integer.MAX_VALUE) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Invalid bonus quantity");
            }
            if (delta > 0) bonuses.grant(userId, bonusId, delta);
            else jdbc.update("UPDATE user_bonuses SET quantity=? WHERE user_id=? AND bonuses_id=?",
                    (int) next, userId, bonusId);
        }
        jdbc.update("""
                INSERT INTO developer_adjustments(user_id, operation_id, kind, bonus_id, delta)
                VALUES (?, ?, ?, ?, ?)
                """, userId, operationId, kind, bonusId, delta);
    }

    private record Operation(String kind, Long bonusId, int delta) {}
}
