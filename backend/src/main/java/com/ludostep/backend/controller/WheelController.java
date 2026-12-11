package com.ludostep.backend.controller;

import com.ludostep.backend.service.WheelService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import java.util.List;
import java.util.UUID;

import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/users/{userId}/wheel")
public class WheelController {
    private final WheelService wheel;

    public WheelController(WheelService wheel) {
        this.wheel = wheel;
    }

    @GetMapping
    public WheelService.WheelInfo info(@PathVariable long userId, Authentication authentication) {
        checkOwner(userId, authentication);
        return wheel.info(userId);
    }

    @PostMapping("/spin")
    public WheelService.SpinResult spin(@PathVariable long userId,
            @Valid @RequestBody SpinRequest request, Authentication authentication) {
        checkOwner(userId, authentication);
        return wheel.spin(userId, request.operationId());
    }

    @GetMapping("/spin/{operationId}")
    public WheelService.SpinResult completedSpin(@PathVariable long userId,
            @PathVariable UUID operationId, Authentication authentication) {
        checkOwner(userId, authentication);
        return wheel.completedSpin(userId, operationId);
    }

    @GetMapping("/history")
    public List<WheelService.SpinResult> history(@PathVariable long userId,
            @RequestParam(defaultValue = "20") int limit, Authentication authentication) {
        checkOwner(userId, authentication);
        return wheel.history(userId, limit);
    }

    private void checkOwner(long userId, Authentication authentication) {
        if (authentication == null || !authentication.isAuthenticated() || userId <= 0
                || !Long.toString(userId).equals(authentication.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "ACCESS_DENIED");
        }
    }

    public record SpinRequest(@NotNull UUID operationId) {}
}
