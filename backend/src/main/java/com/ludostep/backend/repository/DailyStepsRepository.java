package com.ludostep.backend.repository;

import java.time.LocalDate;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

@Repository
public class DailyStepsRepository {
    private final JdbcTemplate jdbc;

    public DailyStepsRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public int saveMaximum(long userId, LocalDate date, int count) {
        return jdbc.queryForObject("""
                INSERT INTO daily_steps (user_id, step_date, step_count, synced_at)
                VALUES (?, ?, ?, CURRENT_TIMESTAMP)
                ON CONFLICT (user_id, step_date) DO UPDATE SET
                    step_count = GREATEST(daily_steps.step_count, EXCLUDED.step_count),
                    synced_at = CURRENT_TIMESTAMP
                RETURNING step_count
                """, Integer.class, userId, date, count);
    }
}
