package com.ludostep.backend.controller;

import com.ludostep.backend.service.StreakService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Min;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/users/{userId}/streak")
public class StreakController {
    private final StreakService streaks;

    public StreakController(StreakService streaks) {
        this.streaks = streaks;
    }

    @GetMapping("/summary")
    public StreakService.StreakSummary summary(
            @PathVariable("userId") long userId,
            Authentication auth) {
        checkOwner(userId, auth);
        return streaks.summary(userId);
    }

    @PostMapping("/check")
    public StreakService.StreakStatus check(
            @PathVariable("userId") long userId,
            @Valid @RequestBody DailyGoalRequest request,
            Authentication auth) {
        checkOwner(userId, auth);
        return streaks.check(userId, request.dailyGoal());
    }

    @PostMapping("/resolve")
    public StreakService.StreakStatus resolve(
            @PathVariable("userId") long userId,
            @Valid @RequestBody ResolveRequest request,
            Authentication auth) {
        checkOwner(userId, auth);
        return streaks.resolve(userId, request.dailyGoal(), request.decision());
    }

    @PostMapping("/acknowledge")
    public StreakService.StreakStatus acknowledge(
            @PathVariable("userId") long userId,
            @Valid @RequestBody DailyGoalRequest request,
            Authentication auth) {
        checkOwner(userId, auth);
        return streaks.acknowledgeResetNotice(userId, request.dailyGoal());
    }

    private void checkOwner(long userId, Authentication auth) {
        if (auth == null || !auth.isAuthenticated() || userId <= 0
                || !Long.toString(userId).equals(auth.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Access denied");
        }
    }

    public record DailyGoalRequest(@Min(1) int dailyGoal) {}
    public record ResolveRequest(@Min(1) int dailyGoal, String decision) {}
}
