package com.ludostep.backend.service;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDate;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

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

    // Called after the daily_steps upsert, in the same transaction.
    @Transactional
    public void credit(long userId, LocalDate date, int steps) {
        jdbc.update("""
                INSERT INTO daily_resource_accruals(user_id, step_date, exchange_rate)
                VALUES (?, ?, ?) ON CONFLICT DO NOTHING
                """, userId, date, exchangeRate);
        var day = jdbc.queryForObject("""
                SELECT exchange_rate, multiplier, credited_resource FROM daily_resource_accruals
                WHERE user_id=? AND step_date=? FOR UPDATE
                """, (rs, row) -> new Day(rs.getInt(1), rs.getBigDecimal(2), rs.getLong(3)), userId, date);
        long total = calculate(steps, day.rate(), day.multiplier());
        long delta = total - day.credited();
        if (delta <= 0) return;
        jdbc.update("""
                INSERT INTO resources(user_id, amount, earn_total) VALUES (?, ?, ?)
                ON CONFLICT (user_id) DO UPDATE SET
                    amount=resources.amount+EXCLUDED.amount,
                    earn_total=resources.earn_total+EXCLUDED.earn_total
                """, userId, delta, delta);
        jdbc.update("""
                UPDATE daily_resource_accruals SET credited_resource=? WHERE user_id=? AND step_date=?
                """, total, userId, date);
        jdbc.update("""
                INSERT INTO resource_transactions(user_id, amount, transaction_type, step_date)
                VALUES (?, ?, 'earn', ?)
                """, userId, delta, date);
    }

    @Transactional(readOnly = true)
    public Balance balance(long userId) {
        return jdbc.queryForObject("""
                SELECT COALESCE(r.amount, 0), COALESCE(r.earn_total, 0), COALESCE(r.spent_total, 0)
                FROM users u LEFT JOIN resources r ON r.user_id=u.id WHERE u.id=?
                """, (rs, row) -> new Balance(rs.getLong(1), rs.getLong(2), rs.getLong(3), exchangeRate), userId);
    }

    private record Day(int rate, BigDecimal multiplier, long credited) {}
    public record Balance(long balance, long earnTotal, long spentTotal, int stepsPerResource) {}
}
