package com.ludostep.backend.service;

import com.ludostep.backend.dto.UserLoginRequest;
import com.ludostep.backend.dto.UserRegistrationRequest;
import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.web.server.ResponseStatusException;

import java.util.Optional;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
class UserServiceAdditionalTest {
    @Mock UserRepository userRepository;
    @Mock PasswordEncoder passwordEncoder;
    @InjectMocks UserService userService;

    @Test void registrationTrimsUsernameAndNormalizesEmail() {
        when(userRepository.save(any(User.class))).thenAnswer(invocation -> invocation.getArgument(0));
        User saved = userService.register(new UserRegistrationRequest(
                "  Alice  ", "  ALICE@Example.COM  ", "password123", null, null));
        assertEquals("Alice", saved.getUsername());
        assertEquals("alice@example.com", saved.getEmail());
        verify(userRepository).existsByUsername("Alice");
        verify(userRepository).existsByEmail("alice@example.com");
        verify(passwordEncoder).encode("password123");
    }

    @Test void duplicateUsernameIsCheckedBeforeEmailAndPasswordHashing() {
        when(userRepository.existsByUsername("Alice")).thenReturn(true);
        assertThrows(IllegalArgumentException.class, () -> userService.register(
                new UserRegistrationRequest(" Alice ", "alice@example.com", "password123", null, null)));
        verify(userRepository, never()).existsByEmail(anyString());
        verifyNoInteractions(passwordEncoder);
        verify(userRepository, never()).save(any());
    }

    @Test void loginNormalizesEmailAndDoesNotSaveWhenPasswordWrong() {
        User existing = new User();
        existing.setPasswordHash("stored-hash");
        when(userRepository.findByEmail("alice@example.com")).thenReturn(Optional.of(existing));
        when(passwordEncoder.matches("incorrect", "stored-hash")).thenReturn(false);
        ResponseStatusException exception = assertThrows(ResponseStatusException.class,
                () -> userService.login(new UserLoginRequest(" ALICE@EXAMPLE.COM ", "incorrect")));
        assertEquals(401, exception.getStatusCode().value());
        assertNull(existing.getDateLastLogin());
        verify(userRepository, never()).save(any());
    }
}
