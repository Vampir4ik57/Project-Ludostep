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
import org.springframework.mock.web.MockHttpSession;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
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
    @Test void resourceCreditsOnlyDifferenceAndKeepsDaysSeparate() throws Exception {
        long id = createUser();
        send(id, DATE, 170, 170);
        send(id, DATE, 240, 240);
        send(id, DATE, 240, 240);
        send(id, DATE, 90, 240);
        send(id, DATE.plusDays(1), 99, 99);
        assertEquals(2L, jdbc.queryForObject("SELECT amount FROM resources WHERE user_id=?", Long.class, id));
        assertEquals(2L, jdbc.queryForObject("SELECT count(*) FROM resource_transactions WHERE user_id=?", Long.class, id));
        send(id, DATE, 500, 500);
        assertEquals(5L, jdbc.queryForObject("SELECT amount FROM resources WHERE user_id=?", Long.class, id));
    }

    private record Account(long id, MockHttpSession session) {}

    private Account registerAndLogin() throws Exception {
        String email = "steps-" + UUID.randomUUID() + "@example.com";
        mvc.perform(post("/api/users").with(csrf()).contentType("application/json")
                .content("""
                        {"displayName":"Shared display name","email":"%s","password":"password123"}
                        """.formatted(email)))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.displayName").value("Shared display name"));
        long id = users.findByEmail(email).orElseThrow().getId();
        var session = (MockHttpSession) mvc.perform(post("/api/users/login").with(csrf())
                .contentType("application/json")
                .content("""
                        {"email":"%s","password":"password123"}
                        """.formatted(email)))
                .andExpect(status().isOk()).andExpect(jsonPath("$.id").value(id))
                .andReturn().getRequest().getSession(false);
        assertNotNull(session);
        return new Account(id, session);
    }

    @Test void emailLoginAllowsOwnerToSync() throws Exception {
        Account owner = registerAndLogin();
        mvc.perform(put("/api/users/" + owner.id() + "/daily-steps/" + DATE)
                .session(owner.session()).with(csrf()).contentType("application/json")
                .content("{\"stepCount\":450}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.stepCount").value(450));
        assertEquals(450, stored(owner.id(), DATE));
    }

    @Test void sameDisplayNameDoesNotGrantAccessToAnotherAccount() throws Exception {
        Account a = registerAndLogin(), b = registerAndLogin();
        assertNotEquals(a.id(), b.id());
        mvc.perform(put("/api/users/" + b.id() + "/daily-steps/" + DATE)
                .session(b.session()).with(csrf()).contentType("application/json")
                .content("{\"stepCount\":200}"))
                .andExpect(status().isOk());
        mvc.perform(put("/api/users/" + b.id() + "/daily-steps/" + DATE)
                .session(a.session()).with(csrf()).contentType("application/json")
                .content("{\"stepCount\":900}"))
                .andExpect(status().isForbidden());
        assertEquals(200, stored(b.id(), DATE));
    }
}
