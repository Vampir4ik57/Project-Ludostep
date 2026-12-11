package com.ludostep.backend.controller;

import com.ludostep.backend.service.AchievementService;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/users/{userId}/achievements")
public class AchievementController {
    private final AchievementService achievements;

    public AchievementController(AchievementService achievements) {
        this.achievements = achievements;
    }

    @GetMapping
    public AchievementService.Snapshot snapshot(@PathVariable("userId") long userId, Authentication auth) {
        checkOwner(userId, auth);
        return achievements.snapshot(userId);
    }

    @PostMapping("/{achievementId}/claim")
    public AchievementService.ClaimResult claim(@PathVariable("userId") long userId,
            @PathVariable("achievementId") long achievementId, Authentication auth) {
        checkOwner(userId, auth);
        return achievements.claim(userId, achievementId);
    }

    private void checkOwner(long userId, Authentication auth) {
        if (auth == null || !auth.isAuthenticated() || userId <= 0
                || !Long.toString(userId).equals(auth.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Access denied");
        }
    }
}
