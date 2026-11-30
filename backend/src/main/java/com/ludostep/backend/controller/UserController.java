package com.ludostep.backend.controller;

import com.ludostep.backend.dto.UserRegistrationRequest;
import com.ludostep.backend.dto.UserResponse;
import com.ludostep.backend.service.UserService;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import com.ludostep.backend.dto.UserParametersRequest;
import com.ludostep.backend.dto.UserParametersResponse;
import com.ludostep.backend.dto.UserLoginRequest;

import java.net.URI;

@RestController
@RequestMapping("/api/users")
public class UserController {

    private final UserService userService;

    public UserController(UserService userService) {
        this.userService = userService;
    }

    @GetMapping("/{id}")
    public ResponseEntity<UserResponse> getUserById(
            @PathVariable Long id
    ) {
        return userService.findById(id)
                .map(UserResponse::from)
                .map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.notFound().build());
    }

    @PostMapping
    public ResponseEntity<UserResponse> registerUser(
            @Valid @RequestBody UserRegistrationRequest request
    ) {
        var user = userService.register(request);

        URI location = URI.create("/api/users/" + user.getId());

        return ResponseEntity
                .created(location)
                .body(UserResponse.from(user));
    }

    @GetMapping("/{id}/parameters")
    public ResponseEntity<UserParametersResponse> getParameters(
            @PathVariable Long id
    ) {
        return userService.findById(id)
                .map(UserParametersResponse::from)
                .map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.notFound().build());
    }

    @PutMapping("/{id}/parameters")
    public ResponseEntity<UserParametersResponse> updateParameters(
            @PathVariable Long id,
            @Valid @RequestBody UserParametersRequest request
    ) {
        var user = userService.updateParameters(id, request);

        return ResponseEntity.ok(
                UserParametersResponse.from(user)
        );
    }

    @PostMapping("/login")
    public ResponseEntity<UserResponse> login(
            @Valid @RequestBody UserLoginRequest request
    ) {
        var user = userService.login(request);

        return ResponseEntity.ok(
                UserResponse.from(user)
        );
    }
}