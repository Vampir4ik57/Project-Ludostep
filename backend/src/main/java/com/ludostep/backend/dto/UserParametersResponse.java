package com.ludostep.backend.dto;

import com.ludostep.backend.entity.User;
import java.math.BigDecimal;
import java.time.LocalDate;

public record UserParametersResponse(
        BigDecimal heightCm,
        BigDecimal weightKg,
        LocalDate birthDate,
        String gender
) {
    public static UserParametersResponse from(User user) {
        return new UserParametersResponse(
                user.getHeightCm(),
                user.getWeightKg(),
                user.getBirthDate(),
                user.getGender()
        );
    }
}