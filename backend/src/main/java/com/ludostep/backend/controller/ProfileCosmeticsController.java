package com.ludostep.backend.controller;

import com.ludostep.backend.service.ProfileCosmeticsService;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api/users/{userId}/profile/cosmetics")
public class ProfileCosmeticsController {
    private final ProfileCosmeticsService cosmetics;

    public ProfileCosmeticsController(ProfileCosmeticsService cosmetics) {
        this.cosmetics = cosmetics;
    }

    @GetMapping
    public ProfileCosmeticsService.CosmeticsResponse get(
            @PathVariable long userId, Authentication authentication) {
        checkOwner(userId, authentication);
        return cosmetics.get(userId);
    }

    /** Null IDs clear a slot; non-null IDs must be in this user's inventory. */
    @PutMapping
    public ProfileCosmeticsService.CosmeticsResponse update(
            @PathVariable long userId,
            @Valid @RequestBody ProfileCosmeticsService.SelectionRequest request,
            Authentication authentication) {
        checkOwner(userId, authentication);
        return cosmetics.update(userId, request);
    }

    @PutMapping("/selection/{slot}")
    public ProfileCosmeticsService.CosmeticsResponse updateSlot(
            @PathVariable long userId, @PathVariable String slot,
            @RequestBody SlotRequest request, Authentication authentication) {
        checkOwner(userId, authentication);
        return cosmetics.updateSlot(userId, slot, request.itemId());
    }

    public record SlotRequest(Long itemId) {}

    private void checkOwner(long userId, Authentication authentication) {
        if (authentication == null || !authentication.isAuthenticated() || userId <= 0
                || !Long.toString(userId).equals(authentication.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "ACCESS_DENIED");
        }
    }
}
