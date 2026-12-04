package com.ludostep.backend.integration;

import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import java.time.LocalDate;
import java.util.UUID;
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
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
@Transactional
class DailyStepsIntegrationTest {
    @Autowired MockMvc mvc;
    @Autowired UserRepository users;
    @Autowired JdbcTemplate jdbc;
    private static final LocalDate DATE = LocalDate.of(2025, 1, 1);

    private long createUser() {
        String name = "steps-" + UUID.randomUUID();
        User u = new User();
        u.setDisplayName(name);
        u.setDisplayName(name);
        u.setEmail(name + "@example.com");
        u.setPasswordHash("test-hash");
        return users.saveAndFlush(u).getId();
    }
    private void send(long id, LocalDate date, int count, int expected) throws Exception {
        mvc.perform(put("/api/users/" + id + "/daily-steps/" + date)
                .with(user(Long.toString(id))).with(csrf()).contentType("application/json")
                .content("{\"stepCount\":" + count + "}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.stepCount").value(expected));
    }
    private int stored(long id, LocalDate date) {
        return jdbc.queryForObject("SELECT step_count FROM daily_steps WHERE user_id=? AND step_date=?",
                Integer.class, id, date);
    }
    @Test void upsertIsIdempotentAndDoesNotLowerCount() throws Exception {
        long id = createUser();
        send(id, DATE, 100, 100);
        var created = jdbc.queryForObject("SELECT created_at FROM daily_steps WHERE user_id=? AND step_date=?",
                java.sql.Timestamp.class, id, DATE);
        send(id, DATE, 100, 100);
        send(id, DATE, 250, 250);
        send(id, DATE, 90, 250);
        assertEquals(250, stored(id, DATE));
        assertEquals(1L, jdbc.queryForObject("SELECT count(*) FROM daily_steps WHERE user_id=? AND step_date=?",
                Long.class, id, DATE));
        assertEquals(created, jdbc.queryForObject("SELECT created_at FROM daily_steps WHERE user_id=? AND step_date=?",
                java.sql.Timestamp.class, id, DATE));
        assertNotNull(jdbc.queryForObject("SELECT synced_at FROM daily_steps WHERE user_id=? AND step_date=?",
                java.sql.Timestamp.class, id, DATE));
    }
    @Test void usersAndDatesAreIndependent() throws Exception {
        long a = createUser(), b = createUser();
        send(a, DATE, 100, 100);
        send(a, DATE.plusDays(1), 0, 0);
        send(b, DATE, 300, 300);
        assertEquals(100, stored(a, DATE));
        assertEquals(0, stored(a, DATE.plusDays(1)));
        assertEquals(300, stored(b, DATE));
    }
}
