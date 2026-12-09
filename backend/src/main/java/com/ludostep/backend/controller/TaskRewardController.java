package com.ludostep.backend.controller;

import com.ludostep.backend.service.TaskRewardService;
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
}
