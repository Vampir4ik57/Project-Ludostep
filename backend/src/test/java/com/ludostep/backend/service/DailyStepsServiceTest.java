package com.ludostep.backend.service;

import com.ludostep.backend.repository.DailyStepsRepository;
import java.time.LocalDate;
import java.time.ZoneOffset;
import org.junit.jupiter.api.Test;
import org.springframework.web.server.ResponseStatusException;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class DailyStepsServiceTest {
    private final DailyStepsRepository repository = mock(DailyStepsRepository.class);
    private final DailyStepsService service = new DailyStepsService(repository, mock(ResourceService.class));
    private final LocalDate today = LocalDate.now(ZoneOffset.UTC);

    @Test void futureDateRejected() {
        assertThrows(ResponseStatusException.class, () -> service.sync(1, today.plusDays(2), 100));
        verifyNoInteractions(repository);
    }
    @Test void tomorrowUtcAllowedForTimeZones() {
        when(repository.saveMaximum(1, today.plusDays(1), 100)).thenReturn(100);
        assertEquals(100, service.sync(1, today.plusDays(1), 100).stepCount());
    }
    @Test void zeroCountAccepted() {
        when(repository.saveMaximum(1, today, 0)).thenReturn(0);
        assertEquals(0, service.sync(1, today, 0).stepCount());
        verify(repository).saveMaximum(1, today, 0);
    }
    @Test void negativeCountRejected() {
        assertThrows(ResponseStatusException.class, () -> service.sync(1, today, -1));
        verifyNoInteractions(repository);
    }
    @Test void returnsActualStoredCount() {
        when(repository.saveMaximum(1, today, 100)).thenReturn(200);
        var response = service.sync(1, today, 100);
        assertEquals(200, response.stepCount());
        assertEquals(today.toString(), response.stepDate());
    }
}
