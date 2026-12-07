package com.ludostep.backend.dto;

import com.ludostep.backend.entity.User;

import java.time.Instant;
import java.time.LocalDate;

public record UserResponse(
        Long id,
        String username,
        String displayName,
        String email,
        String avatarUrl,
        LocalDate birthDate,
        String gender,
        Instant dateRegistration
) {

    public static UserResponse from(User user) {
        String avatarUrl = user.getAvatarStorageKey() == null
                ? null
                : "/api/users/" + user.getId() + "/avatar";
        String displayName = user.getDisplayName();
        if (displayName == null || displayName.isBlank()) {
            displayName = user.getUsername();
        }
        return new UserResponse(
                user.getId(),
                user.getUsername(),
                displayName,
                user.getEmail(),
                avatarUrl,
                user.getBirthDate(),
                user.getGender(),
                user.getDateRegistration()
        );
    }
}
