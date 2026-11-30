package com.ludostep.backend.config;

import com.ludostep.backend.controller.UserController;
import com.ludostep.backend.service.UserService;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import static org.mockito.Mockito.verifyNoInteractions;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@WebMvcTest(UserController.class)
@Import(SecurityConfig.class)
class SecurityConfigTest {
    @Autowired MockMvc mockMvc;
    @MockitoBean UserService userService;

    @Test void csrfEndpointIsPublic() throws Exception {
        mockMvc.perform(get("/api/users/csrf")).andExpect(status().isOk());
    }

    @Test void anonymousCannotReadUser() throws Exception {
        mockMvc.perform(get("/api/users/1")).andExpect(status().isUnauthorized());
        verifyNoInteractions(userService);
    }

    @Test void anonymousCannotReadParameters() throws Exception {
        mockMvc.perform(get("/api/users/1/parameters")).andExpect(status().isUnauthorized());
        verifyNoInteractions(userService);
    }

    @Test void anonymousCannotUpdateParametersEvenWithCsrf() throws Exception {
        mockMvc.perform(put("/api/users/1/parameters").with(csrf())
                .contentType(MediaType.APPLICATION_JSON).content(validParameters()))
                .andExpect(status().isUnauthorized());
        verifyNoInteractions(userService);
    }

    @Test void authenticatedUserCannotUpdateWithoutCsrf() throws Exception {
        mockMvc.perform(put("/api/users/1/parameters").with(user("1"))
                .contentType(MediaType.APPLICATION_JSON).content(validParameters()))
                .andExpect(status().isForbidden());
        verifyNoInteractions(userService);
    }

    @Test void registrationRequiresCsrfEvenThoughEndpointIsPublic() throws Exception {
        mockMvc.perform(post("/api/users").contentType(MediaType.APPLICATION_JSON)
                .content("{\"username\":\"Alice\",\"email\":\"alice@example.com\",\"password\":\"password123\"}"))
                .andExpect(status().isForbidden());
        verifyNoInteractions(userService);
    }

    @Test void loginRequiresCsrfEvenThoughEndpointIsPublic() throws Exception {
        mockMvc.perform(post("/api/users/login").contentType(MediaType.APPLICATION_JSON)
                .content("{\"email\":\"alice@example.com\",\"password\":\"password123\"}"))
                .andExpect(status().isForbidden());
        verifyNoInteractions(userService);
    }

    @Test void logoutRequiresCsrf() throws Exception {
        mockMvc.perform(post("/api/users/logout").with(user("1")))
                .andExpect(status().isForbidden());
    }

    @Test void authenticatedUserCannotReadAnotherUsersProfile() throws Exception {
        mockMvc.perform(get("/api/users/2").with(user("1")))
                .andExpect(status().isForbidden());
        verifyNoInteractions(userService);
    }

    @Test void authenticatedUserCannotReadAnotherUsersParameters() throws Exception {
        mockMvc.perform(get("/api/users/2/parameters").with(user("1")))
                .andExpect(status().isForbidden());
        verifyNoInteractions(userService);
    }

    @Test void authenticatedUserCannotUpdateAnotherUsersParameters() throws Exception {
        mockMvc.perform(put("/api/users/2/parameters").with(user("1")).with(csrf())
                .contentType(MediaType.APPLICATION_JSON).content(validParameters()))
                .andExpect(status().isForbidden());
        verifyNoInteractions(userService);
    }

    private static String validParameters() {
        return "{\"heightCm\":180,\"weightKg\":75,\"birthDate\":\"2000-01-01\",\"gender\":\"Мужской\"}";
    }
}
