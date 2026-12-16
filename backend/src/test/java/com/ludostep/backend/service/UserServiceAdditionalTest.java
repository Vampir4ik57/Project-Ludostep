package com.ludostep.backend.service;

import com.ludostep.backend.dto.UserLoginRequest;
import com.ludostep.backend.dto.UserRegistrationRequest;
import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import org.junit.jupiter.api.Test;
import org.springframework.test.util.ReflectionTestUtils;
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

    @Mock WelcomeGiftService welcomeGiftService;
    @Mock RouteService routes;
    @InjectMocks UserService userService;

    @Test void registrationNormalizesUsernameAndEmailAndLeavesDisplayNameEmpty() {
        when(userRepository.existsByUsernameIgnoreCase("alice")).thenReturn(false);
        when(userRepository.existsByEmail("alice@example.com")).thenReturn(false);
        when(userRepository.saveAndFlush(any(User.class))).thenAnswer(invocation -> {
            User persisted = invocation.getArgument(0);
            ReflectionTestUtils.setField(persisted, "id", 101L);
            return persisted;
        });

        User saved = userService.register(new UserRegistrationRequest(
                "  Alice  ", null, "  ALICE@Example.COM  ", "password123", null, null));

        assertEquals("alice", saved.getUsername());
        assertNull(saved.getDisplayName());
        assertEquals("alice@example.com", saved.getEmail());
        verify(userRepository).existsByUsernameIgnoreCase("alice");
        verify(userRepository).existsByEmail("alice@example.com");
        verify(passwordEncoder).encode("password123");
        verify(welcomeGiftService).grantToNewUser(101L);
    }

    @Test void duplicateDisplayNamesAreAllowed() {
        java.util.concurrent.atomic.AtomicLong ids = new java.util.concurrent.atomic.AtomicLong(201L);
        when(userRepository.saveAndFlush(any(User.class))).thenAnswer(invocation -> {
            User persisted = invocation.getArgument(0);
            ReflectionTestUtils.setField(persisted, "id", ids.getAndIncrement());
            return persisted;
        });
        when(userRepository.existsByUsernameIgnoreCase(anyString())).thenReturn(false);
        when(userRepository.existsByEmail(anyString())).thenReturn(false);
        User first = userService.register(new UserRegistrationRequest("alice1", "Same display", "alice1@example.com", "password123", null, null));
        User second = userService.register(new UserRegistrationRequest("alice2", "Same display", "alice2@example.com", "password123", null, null));
        assertEquals("Same display", first.getDisplayName());
        assertEquals("Same display", second.getDisplayName());
        assertNotEquals(first.getEmail(), second.getEmail());
        verify(userRepository, times(2)).saveAndFlush(any(User.class));
        verify(welcomeGiftService).grantToNewUser(201L);
        verify(welcomeGiftService).grantToNewUser(202L);
    }

    @Test void duplicateEmailIsCheckedBeforePasswordHashing() {
        when(userRepository.existsByUsernameIgnoreCase("alice")).thenReturn(false);
        when(userRepository.existsByEmail("alice@example.com")).thenReturn(true);

        ResponseStatusException exception = assertThrows(ResponseStatusException.class, () ->
                userService.register(new UserRegistrationRequest("Alice", null, "alice@example.com", "password123", null, null)));

        assertEquals(409, exception.getStatusCode().value());
        verifyNoInteractions(passwordEncoder);
        verify(userRepository, never()).save(any());
    }

    @Test void duplicateUsernameIsRejectedEvenWhenEmailIsDifferent() {
        when(userRepository.existsByUsernameIgnoreCase("alice")).thenReturn(true);

        ResponseStatusException exception = assertThrows(ResponseStatusException.class, () ->
                userService.register(new UserRegistrationRequest(
                        " Alice ", null, "different@example.com", "password123", null, null)));

        assertEquals(409, exception.getStatusCode().value());
        verify(userRepository, never()).saveAndFlush(any());
        verifyNoInteractions(passwordEncoder);
        verifyNoInteractions(welcomeGiftService);
    }

    @Test void loginSupportsUsername() {
        User existing = new User();
        ReflectionTestUtils.setField(existing, "id", 101L);
        existing.setUsername("alice");
        existing.setPasswordHash("stored-hash");
        when(userRepository.findByUsernameIgnoreCase("alice")).thenReturn(Optional.of(existing));
        when(passwordEncoder.matches("password123", "stored-hash")).thenReturn(true);
        when(userRepository.save(existing)).thenReturn(existing);

        User loggedIn = userService.login(new UserLoginRequest(" ALICE ", "password123"));

        assertSame(existing, loggedIn);
        assertNotNull(loggedIn.getDateLastLogin());
        verify(userRepository).findByUsernameIgnoreCase("alice");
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
