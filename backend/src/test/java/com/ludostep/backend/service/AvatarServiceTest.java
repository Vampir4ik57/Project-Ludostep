package com.ludostep.backend.service;

import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.server.ResponseStatusException;

import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class AvatarServiceTest {

    @Mock
    private UserRepository userRepository;

    @Mock
    private AvatarStorageService storageService;

    @InjectMocks
    private AvatarService avatarService;

    @BeforeEach
    void setUp() {
        TransactionSynchronizationManager.initSynchronization();
    }

    @AfterEach
    void tearDown() {
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.clearSynchronization();
        }
    }

    @Test
    void deleteClearsAvatarKeyAndDeletesFileAfterCommit() {
        User user = new User();
        String oldKey = "2e7a5a35-ff9b-4dd8-9d8a-7b6e2d3f4a10.jpg";
        user.setAvatarStorageKey(oldKey);
        when(userRepository.findById(5L)).thenReturn(Optional.of(user));
        when(userRepository.save(user)).thenReturn(user);

        avatarService.delete(5L);

        assertNull(user.getAvatarStorageKey());
        verify(userRepository).save(user);
        verify(storageService, never()).delete(oldKey);

        List<TransactionSynchronization> synchronizations =
                TransactionSynchronizationManager.getSynchronizations();
        synchronizations.forEach(sync -> sync.afterCompletion(TransactionSynchronization.STATUS_COMMITTED));

        verify(storageService).delete(oldKey);
    }

    @Test
    void deleteWithoutExistingAvatarIsIdempotent() {
        User user = new User();
        when(userRepository.findById(5L)).thenReturn(Optional.of(user));

        avatarService.delete(5L);

        verify(userRepository, never()).save(user);
        verify(storageService, never()).delete(org.mockito.ArgumentMatchers.anyString());
    }

    @Test
    void deleteUnknownUserReturnsNotFound() {
        when(userRepository.findById(99L)).thenReturn(Optional.empty());

        ResponseStatusException exception = assertThrows(
                ResponseStatusException.class,
                () -> avatarService.delete(99L)
        );

        assertEquals(404, exception.getStatusCode().value());
    }
}
