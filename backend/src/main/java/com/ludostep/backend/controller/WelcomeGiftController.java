package com.ludostep.backend.controller;

import com.ludostep.backend.service.WelcomeGiftService;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/users/{userId}/welcome-gift")
public class WelcomeGiftController {
    private final WelcomeGiftService gifts;

    public WelcomeGiftController(WelcomeGiftService gifts) {
        this.gifts = gifts;
    }

    @GetMapping
    public WelcomeGiftService.WelcomeGiftStatus status(
            @PathVariable("userId") long userId,
            Authentication authentication) {
        checkOwner(userId, authentication);
        return gifts.status(userId);
    }

    @PostMapping("/acknowledge")
    public void acknowledge(
            @PathVariable("userId") long userId,
            Authentication authentication) {
        checkOwner(userId, authentication);
        gifts.acknowledge(userId);
    }

    private void checkOwner(long userId, Authentication authentication) {
        if (authentication == null || !authentication.isAuthenticated() || userId <= 0
                || !Long.toString(userId).equals(authentication.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Access denied");
        }
    }
}
