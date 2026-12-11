package com.ludostep.backend.dto;

import com.fasterxml.jackson.annotation.JsonAlias;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public record UserLoginRequest(
        @JsonAlias("email")
        @NotBlank(message = "Email or username is required")
        @Size(max = 254, message = "Login must not exceed 254 characters")
        String identifier,

        @NotBlank
        @Size(max = 72)
        String password
) {
    @jakarta.validation.constraints.AssertTrue(message = "Password must not exceed 72 UTF-8 bytes")
    public boolean isPasswordByteLengthValid() {
        return password == null || password.getBytes(java.nio.charset.StandardCharsets.UTF_8).length <= 72;
    }
}
