package com.ludostep.backend.dto;

import jakarta.validation.constraints.*;

public record UserLoginRequest(

        @NotBlank
        @Email
        @Size(max = 254)
        String email,

        @NotBlank
        @Size(max = 72)
        String password
) {
}