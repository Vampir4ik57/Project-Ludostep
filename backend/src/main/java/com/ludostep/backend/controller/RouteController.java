package com.ludostep.backend.controller;

import com.ludostep.backend.service.RouteService;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/users/{userId}/routes")
public class RouteController {
    private final RouteService routes;
    public RouteController(RouteService routes) { this.routes = routes; }

    @GetMapping
    public RouteService.Snapshot snapshot(@PathVariable("userId") long userId, Authentication auth) {
        checkOwner(userId, auth);
        return routes.snapshot(userId);
    }

    @PutMapping("/selected/{routeId}")
    public RouteService.Snapshot select(@PathVariable("userId") long userId,
            @PathVariable("routeId") long routeId, Authentication auth) {
        checkOwner(userId, auth);
        return routes.select(userId, routeId);
    }

    private void checkOwner(long userId, Authentication auth) {
        if (auth == null || !auth.isAuthenticated() || userId <= 0
                || !Long.toString(userId).equals(auth.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Access denied");
        }
    }
}
