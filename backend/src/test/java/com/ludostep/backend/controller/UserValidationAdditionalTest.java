package com.ludostep.backend.controller;

import com.ludostep.backend.config.SecurityConfig;
import com.ludostep.backend.service.UserService;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import static org.mockito.Mockito.verifyNoInteractions;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@WebMvcTest(UserController.class)
@Import(SecurityConfig.class)
class UserValidationAdditionalTest {
    @Autowired MockMvc mockMvc;
    @MockitoBean UserService userService;
    @MockitoBean com.ludostep.backend.service.AvatarService avatarService;

    @ParameterizedTest
    @ValueSource(strings = {
            "{}",
            "{\"username\":\"\",\"email\":\"a@example.com\",\"password\":\"password123\"}",
            "{\"username\":\"ab\",\"email\":\"a@example.com\",\"password\":\"password123\"}",
            "{\"username\":\"bad name\",\"email\":\"a@example.com\",\"password\":\"password123\"}",
            "{\"username\":\"Alice\",\"email\":\"not-an-email\",\"password\":\"password123\"}",
            "{\"username\":\"Alice\",\"email\":\"a@example.com\",\"password\":\"short\"}",
            "{\"username\":\"Alice\",\"email\":\"a@example.com\",\"password\":\"password123\",\"birthDate\":\"2999-01-01\"}",
            "{\"username\":\"Alice\",\"email\":\"a@example.com\",\"password\":\"password123\",\"gender\":\"other\"}"
    })
    void registrationRejectsInvalidInput(String body) throws Exception {
        mockMvc.perform(post("/api/users").with(csrf()).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isBadRequest());
        verifyNoInteractions(userService);
    }

    @ParameterizedTest
    @ValueSource(strings = {
            "{}",
            "{\"identifier\":\"\",\"password\":\"password123\"}",
            "{\"identifier\":\"a@example.com\",\"password\":\"\"}"
    })
    void loginRejectsInvalidInput(String body) throws Exception {
        mockMvc.perform(post("/api/users/login").with(csrf()).contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isBadRequest());
        verifyNoInteractions(userService);
    }

    @ParameterizedTest
    @ValueSource(strings = {
            "{\"heightCm\":null,\"weightKg\":70,\"birthDate\":\"2000-01-01\",\"gender\":\"Мужской\"}",
            "{\"heightCm\":180,\"weightKg\":null,\"birthDate\":\"2000-01-01\",\"gender\":\"Мужской\"}",
            "{\"heightCm\":180,\"weightKg\":70,\"birthDate\":null,\"gender\":\"Мужской\"}",
            "{\"heightCm\":180,\"weightKg\":70,\"birthDate\":\"2000-01-01\",\"gender\":null}",
            "{\"heightCm\":180,\"weightKg\":70,\"birthDate\":\"2000-01-01\",\"gender\":\"\"}",
            "{\"heightCm\":180,\"weightKg\":70,\"birthDate\":\"not-a-date\",\"gender\":\"Женский\"}"
    })
    void parametersRejectMissingOrMalformedFields(String body) throws Exception {
        mockMvc.perform(put("/api/users/1/parameters").with(user("1")).with(csrf())
                .contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isBadRequest());
        verifyNoInteractions(userService);
    }
}
