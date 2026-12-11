package com.ludostep.backend.controller;

import com.ludostep.backend.entity.User;
import com.ludostep.backend.service.UserService;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import java.util.Optional;

import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@WebMvcTest(UserController.class)
@org.springframework.context.annotation.Import(com.ludostep.backend.config.SecurityConfig.class)
class UserControllerTest {

    @Autowired
    private MockMvc mockMvc;

    @MockitoBean
    private UserService userService;

    @MockitoBean
    private com.ludostep.backend.service.AvatarService avatarService;

    @Test
    void getUserById_shouldReturnUser_whenUserExists() throws Exception {
        User user = new User();
        user.setUsername("testuser");
        user.setDisplayName("TestUser");
        user.setEmail("test@example.com");

        when(userService.findById(1L))
                .thenReturn(Optional.of(user));

        mockMvc.perform(get("/api/users/1").with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user("1")))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.displayName").value("TestUser"))
                .andExpect(jsonPath("$.email").value("test@example.com"))
                .andExpect(jsonPath("$.passwordHash").doesNotExist());
    }

    @Test
    void registrationRequiresUsernameAndAllowsEmptyDisplayName() throws Exception {
        org.mockito.Mockito.when(userService.register(org.mockito.ArgumentMatchers.any()))
                .thenAnswer(invocation -> {
                    var request = invocation.getArgument(
                            0,
                            com.ludostep.backend.dto.UserRegistrationRequest.class
                    );
                    User user = new User();
                    user.setUsername(request.username());
                    user.setDisplayName(request.displayName());
                    user.setEmail(request.email());
                    return user;
                });

        mockMvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post("/api/users")
                        .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf())
                        .contentType(org.springframework.http.MediaType.APPLICATION_JSON)
                        .content("{\"username\":\"new-player\",\"email\":\"new@example.com\",\"password\":\"password123\"}"))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.username").value("new-player"))
                .andExpect(jsonPath("$.displayName").value(org.hamcrest.Matchers.nullValue()));
    }

    @Test
    void ownerCanDeleteAvatar() throws Exception {
        mockMvc.perform(delete("/api/users/1/avatar")
                        .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user("1"))
                        .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf()))
                .andExpect(status().isNoContent());

        org.mockito.Mockito.verify(avatarService).delete(1L);
    }

    @Test
    void userCannotDeleteAnotherUsersAvatar() throws Exception {
        mockMvc.perform(delete("/api/users/1/avatar")
                        .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user("2"))
                        .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf()))
                .andExpect(status().isForbidden());

        org.mockito.Mockito.verifyNoInteractions(avatarService);
    }

    @Test
    void getUserById_shouldReturnNotFound_whenUserDoesNotExist() throws Exception {
        when(userService.findById(999L))
                .thenReturn(Optional.empty());

        mockMvc.perform(get("/api/users/999").with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user("999")))
                .andExpect(status().isNotFound());
    }

    @Test
    void anonymousCannotRead() throws Exception {
        mockMvc.perform(get("/api/users/1/parameters")).andExpect(status().isUnauthorized());
        org.mockito.Mockito.verifyNoInteractions(userService);
    }

    @org.junit.jupiter.params.ParameterizedTest
    @org.junit.jupiter.params.provider.ValueSource(strings = {
        "{\"heightCm\":0,\"weightKg\":70,\"birthDate\":\"2000-01-01\",\"gender\":\"Мужской\"}",
        "{\"heightCm\":180,\"weightKg\":-1,\"birthDate\":\"2000-01-01\",\"gender\":\"Мужской\"}",
        "{\"heightCm\":180,\"weightKg\":70,\"birthDate\":\"2999-01-01\",\"gender\":\"Мужской\"}",
        "{\"heightCm\":180,\"weightKg\":70,\"birthDate\":\"2000-01-01\",\"gender\":\"invalid\"}",
        "{\"heightCm\":1000,\"weightKg\":70,\"birthDate\":\"2000-01-01\",\"gender\":\"Мужской\"}",
        "{\"heightCm\":180.123,\"weightKg\":70,\"birthDate\":\"2000-01-01\",\"gender\":\"Мужской\"}", "{}"})
    void invalidParametersRejected(String body) throws Exception {
        mockMvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put("/api/users/1/parameters")
                .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user("1"))
                .with(org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.csrf())
                .contentType(org.springframework.http.MediaType.APPLICATION_JSON).content(body)).andExpect(status().isBadRequest());
        org.mockito.Mockito.verifyNoInteractions(userService);
    }
}
