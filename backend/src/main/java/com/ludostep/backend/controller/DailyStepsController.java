package com.ludostep.backend.controller;

import com.ludostep.backend.dto.DailyStepsRequest;
import com.ludostep.backend.dto.DailyStepsResponse;
import com.ludostep.backend.service.DailyStepsService;
import jakarta.validation.Valid;
import java.time.LocalDate;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/users/{userId}/daily-steps")
public class DailyStepsController {
    private final DailyStepsService service;

    public DailyStepsController(DailyStepsService service) {
        this.service = service;
    }

    @PutMapping("/{date}")
    public DailyStepsResponse sync(
            @PathVariable("userId") long userId,
            @PathVariable("date") @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate date,
            @Valid @RequestBody DailyStepsRequest request,
            Authentication authentication) {
        if (authentication == null || !authentication.isAuthenticated()
                || userId <= 0 || !Long.toString(userId).equals(authentication.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Access denied");
        }
        return service.sync(userId, date, request.stepCount());
    }
}
