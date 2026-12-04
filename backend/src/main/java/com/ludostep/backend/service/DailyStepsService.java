package com.ludostep.backend.service;

import com.ludostep.backend.dto.DailyStepsResponse;
import com.ludostep.backend.repository.DailyStepsRepository;
import java.time.LocalDate;
import java.time.ZoneOffset;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

@Service
public class DailyStepsService {
    private final DailyStepsRepository repository;

    public DailyStepsService(DailyStepsRepository repository) {
        this.repository = repository;
    }

    @Transactional
    public DailyStepsResponse sync(long userId, LocalDate date, int count) {
        // Tomorrow in UTC can already be today in the client's time zone.
        if (date.getYear() < 1 || date.isAfter(LocalDate.now(ZoneOffset.UTC).plusDays(1))) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid step date");
        }
        if (count < 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid step count");
        }
        return new DailyStepsResponse(date.toString(), repository.saveMaximum(userId, date, count));
    }
}
