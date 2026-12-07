package com.ludostep.backend.service;

import com.ludostep.backend.dto.ChangePasswordRequest;
import com.ludostep.backend.dto.UpdateAccountRequest;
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
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
class AccountManagementServiceTest {

    @Mock UserRepository userRepository;
    @Mock PasswordEncoder passwordEncoder;
    @InjectMocks UserService userService;

    @Test
    void updateAccountTrimsFieldsAndNormalizesEmail() {
        User user = new User();
        user.setUsername("old-user");
        user.setDisplayName("Old name");
        user.setEmail("old@example.com");
        when(userRepository.findById(7L)).thenReturn(Optional.of(user));
        when(userRepository.existsByUsernameAndIdNot("new-user", 7L)).thenReturn(false);
        when(userRepository.existsByEmailAndIdNot("new@example.com", 7L)).thenReturn(false);
        when(userRepository.save(any(User.class))).thenAnswer(invocation -> invocation.getArgument(0));

        User updated = userService.updateAccount(7L, new UpdateAccountRequest(
                "  new-user  ", "  New Display  ", " NEW@EXAMPLE.COM "
        ));

        assertEquals("new-user", updated.getUsername());
        assertEquals("New Display", updated.getDisplayName());
        assertEquals("new@example.com", updated.getEmail());
        verify(userRepository).save(user);
    }

    @Test
    void updateAccountRejectsTakenEmail() {
        User user = new User();
        user.setUsername("old-user");
        when(userRepository.findById(7L)).thenReturn(Optional.of(user));
        when(userRepository.existsByUsernameAndIdNot("new-user", 7L)).thenReturn(false);
        when(userRepository.existsByEmailAndIdNot("new@example.com", 7L)).thenReturn(true);

        ResponseStatusException exception = assertThrows(ResponseStatusException.class, () ->
                userService.updateAccount(7L, new UpdateAccountRequest(
                        "new-user", "Display", "new@example.com"
                ))
        );

        assertEquals(409, exception.getStatusCode().value());
        verify(userRepository, never()).save(any());
    }

    @Test
    void changePasswordRejectsIncorrectCurrentPassword() {
        User user = new User();
        user.setPasswordHash("existing-hash");
        when(userRepository.findById(7L)).thenReturn(Optional.of(user));
        when(passwordEncoder.matches("wrong", "existing-hash")).thenReturn(false);

        ResponseStatusException exception = assertThrows(ResponseStatusException.class, () ->
                userService.changePassword(7L, new ChangePasswordRequest("wrong", "new-password-123"))
        );

        assertEquals(400, exception.getStatusCode().value());
        verify(passwordEncoder, never()).encode(any());
        verify(userRepository, never()).save(any());
    }

    @Test
    void changePasswordStoresOnlyNewPasswordHash() {
        User user = new User();
        user.setPasswordHash("old-hash");
        when(userRepository.findById(7L)).thenReturn(Optional.of(user));
        when(passwordEncoder.matches("old-password", "old-hash")).thenReturn(true);
        when(passwordEncoder.matches("new-password", "old-hash")).thenReturn(false);
        when(passwordEncoder.encode("new-password")).thenReturn("new-hash");

        userService.changePassword(7L, new ChangePasswordRequest("old-password", "new-password"));

        assertEquals("new-hash", user.getPasswordHash());
        verify(userRepository).save(user);
    }
}
