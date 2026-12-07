package com.ludostep.backend.controller;

import com.ludostep.backend.service.BonusService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api")
public class BonusController {
    private final BonusService bonuses;
    public BonusController(BonusService bonuses) { this.bonuses = bonuses; }

    @GetMapping("/bonuses")
    public List<BonusService.Bonus> catalog() { return bonuses.catalog(); }

    @GetMapping("/users/{userId}/bonuses")
    public BonusService.Inventory inventory(@PathVariable("userId") long userId, Authentication auth) {
        checkOwner(userId, auth);
        return bonuses.inventory(userId);
    }

    @GetMapping("/users/{userId}/bonuses/activations")
    public List<BonusService.Activation> activations(@PathVariable("userId") long userId, Authentication auth) {
        checkOwner(userId, auth);
        return bonuses.activations(userId);
    }

    @PostMapping("/users/{userId}/bonuses/{bonusId}/preview")
    public BonusService.Preview preview(@PathVariable("userId") long userId,
            @PathVariable("bonusId") long bonusId, @Valid @RequestBody PreviewRequest request, Authentication auth) {
        checkOwner(userId, auth);
        return bonuses.preview(userId, bonusId, request.startDate());
    }

    @PostMapping("/users/{userId}/bonuses/{bonusId}/activate")
    public BonusService.ActivationResult activate(@PathVariable("userId") long userId,
            @PathVariable("bonusId") long bonusId, @Valid @RequestBody ActivationRequest request, Authentication auth) {
        checkOwner(userId, auth);
        return bonuses.activate(userId, bonusId, request.startDate(), request.operationId());
    }

    private void checkOwner(long userId, Authentication auth) {
        if (auth == null || !auth.isAuthenticated() || userId <= 0 || !Long.toString(userId).equals(auth.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Access denied");
        }
    }

    public record PreviewRequest(@NotNull LocalDate startDate) {}
    public record ActivationRequest(@NotNull LocalDate startDate, @NotNull UUID operationId) {}
}
