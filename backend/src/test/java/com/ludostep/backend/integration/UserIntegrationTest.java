
package com.ludostep.backend.integration;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.springframework.http.MediaType;

import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
@Transactional
class UserIntegrationTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private UserRepository userRepository;

    @Test
    void getUserById_shouldReturnUser_whenUserExists() throws Exception {
        User user = new User();
        user.setUsername("integration-test-user");
        user.setDisplayName("IntegrationTestUser");
        user.setPasswordHash("integration-test-hash");
        user.setEmail("test@example.com");

        User savedUser = userRepository.saveAndFlush(user);

        mockMvc.perform(get("/api/users/" + savedUser.getId()).with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user(savedUser.getId().toString())))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.id").value(savedUser.getId()))
                .andExpect(jsonPath("$.displayName").value("IntegrationTestUser"))
                .andExpect(jsonPath("$.passwordHash").doesNotExist());
    }

    @Test
    void getUserById_shouldReturnNotFound_whenUserDoesNotExist() throws Exception {
        mockMvc.perform(get("/api/users/999999999").with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user("999999999")))
                .andExpect(status().isNotFound());
    }

    @Test
    void register_shouldCreateUser_whenDataIsValid() throws Exception {
        String request = """
            {
                "username": "registration-test",
                "email": "registration@example.com",
                "password": "password123"
            }
            """;

        mockMvc.perform(post("/api/users").with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf())
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(request))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.id").exists())
                .andExpect(jsonPath("$.username").value("registration-test"))
                .andExpect(jsonPath("$.displayName").value(org.hamcrest.Matchers.nullValue()))
                .andExpect(jsonPath("$.email").value("registration@example.com"))
                .andExpect(jsonPath("$.passwordHash").doesNotExist());
    }

    @Autowired private jakarta.persistence.EntityManager entityManager;

    @Test
    void sessionAndParametersLifecycle() throws Exception {
        String registration = """
                {"username":"lifecycle-user","email":"lifecycle@example.com","password":"password123"}
                """;
        mockMvc.perform(post("/api/users").with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf())
                .contentType(MediaType.APPLICATION_JSON).content(registration)).andExpect(status().isCreated());
        User user = userRepository.findByEmail("lifecycle@example.com").orElseThrow();
        Long id = user.getId();
        org.junit.jupiter.api.Assertions.assertNotEquals("password123", user.getPasswordHash());
        String url = "/api/users/" + id + "/parameters";
        mockMvc.perform(get(url)).andExpect(status().isUnauthorized());
        var session = mockMvc.perform(post("/api/users/login")
                .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf())
                .contentType(MediaType.APPLICATION_JSON)
                .content("""
                        {"email":"lifecycle@example.com","password":"password123"}
                        """))
                .andExpect(status().isOk()).andReturn().getResponse().getCookie("JSESSIONID");
        org.junit.jupiter.api.Assertions.assertNotNull(session, "Login must return JSESSIONID");
        org.junit.jupiter.api.Assertions.assertFalse(session.getValue().isBlank());
        mockMvc.perform(get(url).cookie(session)).andExpect(status().isOk());
        String first = """
                {"heightCm":180.5,"weightKg":75.25,"birthDate":"2000-01-01","gender":"Мужской"}
                """;
        String second = """
                {"heightCm":181.5,"weightKg":72.25,"birthDate":"2001-02-02","gender":"Женский"}
                """;
        long count = userRepository.count();
        for (String body : java.util.List.of(first, second)) {
            mockMvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put(url).cookie(session)
                    .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf())
                    .contentType(MediaType.APPLICATION_JSON).content(body)).andExpect(status().isOk());
        }
        entityManager.flush(); entityManager.clear();
        User saved = userRepository.findById(id).orElseThrow();
        org.junit.jupiter.api.Assertions.assertEquals(new java.math.BigDecimal("181.50"), saved.getHeightCm());
        org.junit.jupiter.api.Assertions.assertEquals(new java.math.BigDecimal("72.25"), saved.getWeightKg());
        org.junit.jupiter.api.Assertions.assertEquals(java.time.LocalDate.of(2001,2,2), saved.getBirthDate());
        org.junit.jupiter.api.Assertions.assertEquals("Женский", saved.getGender());
        org.junit.jupiter.api.Assertions.assertNotNull(saved.getDateLastLogin());
        org.junit.jupiter.api.Assertions.assertEquals(count, userRepository.count());
        mockMvc.perform(get(url).cookie(session)).andExpect(status().isOk())
                .andExpect(jsonPath("$.gender").value("Женский"));
        User other = new User(); other.setUsername("other-lifecycle"); other.setDisplayName("OtherLifecycle"); other.setEmail("other-lifecycle@example.com"); other.setPasswordHash("hash");
        Long otherId = userRepository.saveAndFlush(other).getId();
        String otherUrl = "/api/users/" + otherId + "/parameters";
        mockMvc.perform(get(otherUrl).cookie(session)).andExpect(status().isForbidden());
        mockMvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put(otherUrl).cookie(session)
                .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf())
                .contentType(MediaType.APPLICATION_JSON).content(first)).andExpect(status().isForbidden());
        mockMvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put(url).cookie(session)
                .contentType(MediaType.APPLICATION_JSON).content(first)).andExpect(status().isForbidden());
        mockMvc.perform(post("/api/users/logout").cookie(session)
                .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf()))
                .andExpect(status().isNoContent());
        mockMvc.perform(get(url).cookie(session)).andExpect(status().isUnauthorized());
        mockMvc.perform(get(url)).andExpect(status().isUnauthorized());
    }
}
