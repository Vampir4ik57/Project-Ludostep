package com.ludostep.backend.controller;

import com.ludostep.backend.service.ResourceService;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/users/{userId}/resources")
public class ResourceController {
    private final ResourceService resources;
    public ResourceController(ResourceService resources) { this.resources = resources; }

    @GetMapping
    public ResourceService.Balance balance(@PathVariable("userId") long userId, Authentication auth) {
        checkOwner(userId, auth);
        return resources.balance(userId);
    }

    @GetMapping("/snapshot")
    public ResourceService.Snapshot snapshot(@PathVariable("userId") long userId, Authentication auth) {
        checkOwner(userId, auth);
        return resources.snapshot(userId);
    }

    private void checkOwner(long userId, Authentication auth) {
        if (auth == null || !auth.isAuthenticated() || userId <= 0
                || !Long.toString(userId).equals(auth.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Access denied");
        }
    }
}
