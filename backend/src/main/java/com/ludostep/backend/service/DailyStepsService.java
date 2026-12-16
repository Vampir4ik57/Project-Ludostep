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
    private final ResourceService resources;
    private final RouteService routes;

    public DailyStepsService(DailyStepsRepository repository, ResourceService resources, RouteService routes) {
        this.repository = repository;
        this.resources = resources;
        this.routes = routes;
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
        resources.lockBalance(userId);
        int stored = repository.saveMaximum(userId, date, count);
        resources.credit(userId, date, stored);
        routes.reconcile(userId);
        return new DailyStepsResponse(date.toString(), stored);
    }
}
