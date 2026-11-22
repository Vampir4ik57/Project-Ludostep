package com.ludostep.backend.dto;

import com.ludostep.backend.entity.User;

import java.time.Instant;
import java.time.LocalDate;

public record UserResponse(
        Long id,
        String username,
        String email,
        LocalDate birthDate,
        String gender,
        Instant dateRegistration
) {

    public static UserResponse from(User user) {
        return new UserResponse(
                user.getId(),
                user.getUsername(),
                user.getEmail(),
                user.getBirthDate(),
                user.getGender(),
                user.getDateRegistration()
        );
    }
}