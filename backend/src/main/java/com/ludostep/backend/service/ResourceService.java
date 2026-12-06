package com.ludostep.backend.service;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

@Service
public class ResourceService {
    private final JdbcTemplate jdbc;
    private final int exchangeRate;

    public ResourceService(JdbcTemplate jdbc,
            @Value("${ludostep.resources.steps-per-unit:100}") int exchangeRate) {
        if (exchangeRate <= 0) throw new IllegalArgumentException("Invalid resource exchange rate");
        this.jdbc = jdbc;
        this.exchangeRate = exchangeRate;
    }

    public static long calculate(int steps, int rate, BigDecimal multiplier) {
        return BigDecimal.valueOf(steps).multiply(multiplier)
                .divide(BigDecimal.valueOf(rate), 0, RoundingMode.DOWN).longValueExact();
    }

    // All economy writers must serialize on this account row. A future caller
    // which also changes daily_steps must lock that day BEFORE this row, as sync does.
    private long lockBalance(long userId) {
        jdbc.update("INSERT INTO resources(user_id) VALUES (?) ON CONFLICT DO NOTHING", userId);
        return jdbc.queryForObject("SELECT amount FROM resources WHERE user_id=? FOR UPDATE",
                Long.class, userId);
    }

    // Called after the daily_steps upsert, in the same transaction.
    @Transactional
    public void credit(long userId, LocalDate date, int steps) {
        lockBalance(userId);
        jdbc.update("""
                INSERT INTO daily_resource_accruals(user_id, step_date, exchange_rate)
                VALUES (?, ?, ?) ON CONFLICT DO NOTHING
                """, userId, date, exchangeRate);
        var day = jdbc.queryForObject("""
                SELECT exchange_rate, multiplier, credited_resource FROM daily_resource_accruals
                WHERE user_id=? AND step_date=? FOR UPDATE
                """, (rs, row) -> new Day(rs.getInt(1), rs.getBigDecimal(2), rs.getLong(3)), userId, date);
        long total = calculate(steps, day.rate(), day.multiplier());
        long delta = Math.max(0, total - day.credited());
        // Bump even for a sub-unit step change: snapshot includes daily counts.
        jdbc.update("""
                UPDATE resources SET amount=amount+?, earn_total=earn_total+?,
                    resource_version=resource_version+1 WHERE user_id=?
                """, delta, delta, userId);
        if (delta == 0) return;
        jdbc.update("""
                UPDATE daily_resource_accruals SET credited_resource=? WHERE user_id=? AND step_date=?
                """, total, userId, date);
        jdbc.update("""
                INSERT INTO resource_transactions(user_id, amount, transaction_type, step_date)
                VALUES (?, ?, 'earn', ?)
                """, userId, delta, date);
    }

    /** Internal game-service API only. Caller supplies a stable operation ID,
     * checks game rules and records the game result in the SAME transaction.
     * A retry with the same ID and cost does not debit twice. No public spend API.
     */
    @Transactional
    public Balance spend(long userId, long cost, UUID operationId) {
        if (userId <= 0 || cost <= 0 || operationId == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid debit");
        }
        long available = lockBalance(userId);
        var previous = jdbc.query("""
                SELECT amount, transaction_type FROM resource_transactions
                WHERE user_id=? AND operation_id=?
                """, (rs, row) -> new Debit(rs.getLong(1), rs.getString(2)), userId, operationId);
        if (!previous.isEmpty()) {
            var debit = previous.getFirst();
            if (debit.amount() != cost || !"spend".equals(debit.type())) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Operation ID already used");
            }
            return balance(userId);
        }
        if (available < cost) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Insufficient resources");
        }
        jdbc.update("""
                UPDATE resources SET amount=amount-?, spent_total=spent_total+?,
                    resource_version=resource_version+1 WHERE user_id=?
                """, cost, cost, userId);
        jdbc.update("""
                INSERT INTO resource_transactions(user_id, amount, transaction_type, operation_id)
                VALUES (?, ?, 'spend', ?)
                """, userId, cost, operationId);
        return balance(userId);
    }

    @Transactional(readOnly = true)
    public Balance balance(long userId) {
        return jdbc.queryForObject("""
                SELECT COALESCE(r.amount, 0), COALESCE(r.earn_total, 0), COALESCE(r.spent_total, 0)
                FROM users u LEFT JOIN resources r ON r.user_id=u.id WHERE u.id=?
                """, (rs, row) -> new Balance(rs.getLong(1), rs.getLong(2), rs.getLong(3), exchangeRate), userId);
    }

    // One SELECT, hence one PostgreSQL MVCC snapshot. Balance and daily credits
    // cannot refer to different commits, even during concurrent background sync.
    @Transactional(readOnly = true)
    public Snapshot snapshot(long userId) {
        return jdbc.query("""
                SELECT COALESCE(r.amount,0) AS balance, COALESCE(r.earn_total,0) AS earned,
                    COALESCE(r.spent_total,0) AS spent, COALESCE(r.resource_version,0) AS version,
                    s.step_date, s.step_count, a.exchange_rate, a.multiplier, a.credited_resource
                FROM users u LEFT JOIN resources r ON r.user_id=u.id
                LEFT JOIN daily_steps s ON s.user_id=u.id
                LEFT JOIN daily_resource_accruals a ON a.user_id=s.user_id AND a.step_date=s.step_date
                WHERE u.id=? ORDER BY s.step_date
                """, rs -> {
            if (!rs.next()) throw new ResponseStatusException(HttpStatus.NOT_FOUND, "User not found");
            long balance = rs.getLong("balance"), earned = rs.getLong("earned"),
                    spent = rs.getLong("spent"), version = rs.getLong("version");
            List<DaySnapshot> days = new ArrayList<>();
            do {
                LocalDate date = rs.getObject("step_date", LocalDate.class);
                if (date != null) {
                    Integer rate = rs.getObject("exchange_rate", Integer.class);
                    BigDecimal factor = rs.getBigDecimal("multiplier");
                    days.add(new DaySnapshot(date.toString(), rs.getInt("step_count"), rate,
                            factor == null ? null : factor.movePointRight(2).intValueExact(),
                            rs.getObject("credited_resource", Long.class)));
                }
            } while (rs.next());
            return new Snapshot(balance, earned, spent, exchangeRate, version, List.copyOf(days));
        }, userId);
    }

    private record Day(int rate, BigDecimal multiplier, long credited) {}
    private record Debit(long amount, String type) {}
    public record Balance(long balance, long earnTotal, long spentTotal, int stepsPerResource) {}
    public record DaySnapshot(String stepDate, int stepCount, Integer exchangeRate,
            Integer multiplierHundredths, Long creditedResource) {}
    public record Snapshot(long balance, long earnTotal, long spentTotal, int stepsPerResource,
            long version, List<DaySnapshot> days) {}
}
