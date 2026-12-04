
package com.ludostep.backend.service;

import org.springframework.security.crypto.password.PasswordEncoder;

import com.ludostep.backend.entity.User;
import static org.mockito.Mockito.*;

import com.ludostep.backend.repository.UserRepository;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import com.ludostep.backend.dto.UserRegistrationRequest;

import java.util.Optional;

import static org.junit.jupiter.api.Assertions.*;

@ExtendWith(MockitoExtension.class)
class UserServiceTest {

    @Mock
    private UserRepository userRepository;

    @Mock
    private PasswordEncoder passwordEncoder;

    @InjectMocks
    private UserService userService;

    @Test
    void findById_shouldReturnUser_whenUserExists() {
        User user = new User();
        user.setUsername("TestUser");
        user.setEmail("test@example.com");
        user.setPasswordHash("some-hash");

        when(userRepository.findById(1L))
                .thenReturn(Optional.of(user));

        Optional<User> result = userService.findById(1L);

        assertTrue(result.isPresent());
        assertSame(user, result.get());

        verify(userRepository).findById(1L);
    }

    @Test
    void findById_shouldReturnEmpty_whenUserDoesNotExist() {
        when(userRepository.findById(999L))
                .thenReturn(Optional.empty());

        Optional<User> result = userService.findById(999L);

        assertTrue(result.isEmpty());

        verify(userRepository).findById(999L);
    }

    @Test
    void register_shouldSaveUser_whenDataIsValid() {
        UserRegistrationRequest request = new UserRegistrationRequest(
                "Test User",
                "test@example.com",
                "password123",
                null,
                null
        );

        when(userRepository.existsByUsername("Test User"))
                .thenReturn(false);

        when(userRepository.existsByEmail("test@example.com"))
                .thenReturn(false);

        when(passwordEncoder.encode("password123"))
                .thenReturn("bcrypt-hash");

        when(userRepository.save(any(User.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));

        User result = userService.register(request);

        assertEquals("Test User", result.getUsername());
        assertEquals("Test User", result.getDisplayName());
        assertEquals("test@example.com", result.getEmail());
        assertEquals("bcrypt-hash", result.getPasswordHash());

        verify(passwordEncoder).encode("password123");
        verify(userRepository).save(any(User.class));
    }

    @Test
    void register_shouldThrowException_whenUsernameAlreadyExists() {
        UserRegistrationRequest request = new UserRegistrationRequest(
                "Test User",
                "test@example.com",
                "password123",
                null,
                null
        );

        when(userRepository.existsByUsername("Test User"))
                .thenReturn(true);

        assertThrows(
                IllegalArgumentException.class,
                () -> userService.register(request)
        );

        verify(userRepository, never()).save(any(User.class));
        verify(passwordEncoder, never()).encode(anyString());
    }

    @Test
    void register_shouldThrowException_whenEmailAlreadyExists() {
        UserRegistrationRequest request = new UserRegistrationRequest(
                "Another User",
                "test@example.com",
                "password123",
                null,
                null
        );

        when(userRepository.existsByUsername("Another User"))
                .thenReturn(false);

        when(userRepository.existsByEmail("test@example.com"))
                .thenReturn(true);

        assertThrows(
                IllegalArgumentException.class,
                () -> userService.register(request)
        );

        verify(userRepository, never()).save(any(User.class));
        verify(passwordEncoder, never()).encode(anyString());
    }

    @Test
    void updateParameters_shouldSaveAllFields() {
        User user = new User();
        when(userRepository.findById(1L)).thenReturn(Optional.of(user));
        when(userRepository.save(user)).thenReturn(user);
        var request = new com.ludostep.backend.dto.UserParametersRequest(
                new java.math.BigDecimal("180.50"), new java.math.BigDecimal("75.25"),
                java.time.LocalDate.of(2000, 1, 1), "Женский");
        assertSame(user, userService.updateParameters(1L, request));
        assertEquals(request.heightCm(), user.getHeightCm());
        assertEquals(request.weightKg(), user.getWeightKg());
        assertEquals(request.birthDate(), user.getBirthDate());
        assertEquals(request.gender(), user.getGender());
        verify(userRepository).save(user);
    }

    @Test
    void updateParameters_missingUser() {
        when(userRepository.findById(1L)).thenReturn(Optional.empty());
        var ex = assertThrows(org.springframework.web.server.ResponseStatusException.class,
                () -> userService.updateParameters(1L, null));
        assertEquals(404, ex.getStatusCode().value());
        verify(userRepository, never()).save(any());
    }

    @Test
    void login_successUpdatesTimestamp() {
        User user = new User();
        user.setPasswordHash("hash");
        when(userRepository.findByEmail("test@example.com")).thenReturn(Optional.of(user));
        when(passwordEncoder.matches("password123", "hash")).thenReturn(true);
        when(userRepository.save(user)).thenReturn(user);
        assertSame(user, userService.login(new com.ludostep.backend.dto.UserLoginRequest("TEST@example.com", "password123")));
        assertNotNull(user.getDateLastLogin());
    }

    @Test
    void login_wrongPasswordDoesNotSave() {
        User user = new User();
        user.setPasswordHash("hash");
        when(userRepository.findByEmail("test@example.com")).thenReturn(Optional.of(user));
        var ex = assertThrows(org.springframework.web.server.ResponseStatusException.class,
                () -> userService.login(new com.ludostep.backend.dto.UserLoginRequest("test@example.com", "wrong")));
        assertEquals(401, ex.getStatusCode().value());
        assertNull(user.getDateLastLogin());
        verify(userRepository, never()).save(any());
    }

    @Test
    void login_unknownEmail() {
        when(userRepository.findByEmail("test@example.com")).thenReturn(Optional.empty());
        var ex = assertThrows(org.springframework.web.server.ResponseStatusException.class,
                () -> userService.login(new com.ludostep.backend.dto.UserLoginRequest("test@example.com", "wrong")));
        assertEquals(401, ex.getStatusCode().value());
        verifyNoInteractions(passwordEncoder);
        verify(userRepository, never()).save(any());
    }
}
