package com.ludostep.backend.controller;

import com.ludostep.backend.service.DeveloperService;
import java.util.Map;
import java.util.UUID;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@ConditionalOnProperty(name = "ludostep.dev-mode", havingValue = "true")
@RequestMapping("/api/users/{userId}/developer")
public class DeveloperController {
    private final DeveloperService developer;
    public DeveloperController(DeveloperService developer) { this.developer = developer; }

    @PostMapping("/adjust")
    public Map<String, Boolean> adjust(@PathVariable("userId") long userId,
            @RequestBody Adjustment request, Authentication auth) {
        if (auth == null || !auth.isAuthenticated() || userId <= 0 ||
                !Long.toString(userId).equals(auth.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Access denied");
        }
        if (request == null) throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Missing adjustment");
        developer.adjust(userId, request.bonusId(), request.delta(), request.operationId());
        return Map.of("ok", true);
    }

    public record Adjustment(Long bonusId, int delta, UUID operationId) {}
}
