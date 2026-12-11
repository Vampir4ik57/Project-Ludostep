package com.ludostep.backend.controller;

import com.ludostep.backend.service.TaskRewardService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/users/{userId}/tasks")
public class TaskRewardController {
    private final TaskRewardService tasks;

    public TaskRewardController(TaskRewardService tasks) {
        this.tasks = tasks;
    }

    @GetMapping("/claims")
    public Map<String, List<TaskRewardService.ClaimedTask>> claims(
            @PathVariable("userId") long userId,
            @RequestParam("fromDate") LocalDate fromDate,
            Authentication auth) {
        checkOwner(userId, auth);
        return Map.of("claims", tasks.claims(userId, fromDate));
    }

    @PutMapping("/daily-goal")
    public Map<String, String> saveDailyGoal(
            @PathVariable("userId") long userId,
            @Valid @RequestBody DailyGoalRequest request,
            Authentication auth) {
        checkOwner(userId, auth);
        tasks.saveDailyGoal(userId, request.dailyGoal());
        return Map.of("status", "saved");
    }

    @PostMapping("/collect-expired")
    public Map<String, Integer> collectExpired(
            @PathVariable("userId") long userId,
            @Valid @RequestBody DailyGoalRequest request,
            Authentication auth) {
        checkOwner(userId, auth);
        return Map.of("collectedCount", tasks.collectExpired(userId, request.dailyGoal()).size());
    }

    @GetMapping("/auto-collections/pending")
    public Map<String, List<TaskRewardService.AutoCollectedTask>> pendingAutoCollections(
            @PathVariable("userId") long userId,
            Authentication auth) {
        checkOwner(userId, auth);
        return Map.of("rewards", tasks.pendingAutoCollections(userId));
    }

    @PostMapping("/auto-collections/acknowledge")
    public void acknowledgeAutoCollections(
            @PathVariable("userId") long userId,
            Authentication auth) {
        checkOwner(userId, auth);
        tasks.acknowledgeAutoCollections(userId);
    }

    @PostMapping("/{taskCode}/claim")
    public TaskRewardService.ClaimResult claim(
            @PathVariable("userId") long userId,
            @PathVariable("taskCode") String taskCode,
            @RequestBody ClaimRequest request,
            Authentication auth) {
        checkOwner(userId, auth);
        if (request == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Missing task claim");
        }
        return tasks.claim(userId, taskCode, request.periodStart(), request.dailyGoal());
    }

    private void checkOwner(long userId, Authentication auth) {
        if (auth == null || !auth.isAuthenticated() || userId <= 0
                || !Long.toString(userId).equals(auth.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Access denied");
        }
    }

    public record ClaimRequest(LocalDate periodStart, int dailyGoal) {}

    public record DailyGoalRequest(
            @Min(5_000) @Max(15_000) int dailyGoal) {}
}
