package com.ludostep.backend.dto;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.PositiveOrZero;

public record DailyStepsRequest(
        @NotNull(message = "Step count is required")
        @PositiveOrZero(message = "Step count must not be negative")
        Integer stepCount
) {}
