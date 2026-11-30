package com.ludostep.backend.dto;

import jakarta.validation.constraints.*;
import java.math.BigDecimal;
import java.time.LocalDate;

public record UserParametersRequest(

        @NotNull
        @Positive
        @Digits(integer = 3, fraction = 2)
        BigDecimal heightCm,

        @NotNull
        @Positive
        @Digits(integer = 3, fraction = 2)
        BigDecimal weightKg,

        @NotNull
        @Past
        LocalDate birthDate,

        @NotBlank
        @Pattern(regexp = "Мужской|Женский")
        String gender
) {
}