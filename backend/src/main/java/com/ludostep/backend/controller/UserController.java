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
import com.ludostep.backend.dto.UpdateAccountRequest;
import com.ludostep.backend.dto.ChangePasswordRequest;
import com.ludostep.backend.service.AvatarService;
import com.ludostep.backend.service.AvatarStorageService;

import java.net.URI;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.security.core.Authentication;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.web.context.SecurityContextRepository;
import org.springframework.security.web.csrf.CsrfToken;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.HttpHeaders;
import org.springframework.web.multipart.MultipartFile;
import java.util.Map;
import org.springframework.web.server.ResponseStatusException;
import java.util.List;

@RestController
@RequestMapping("/api/users")
public class UserController {

    private final UserService userService;
    private final AvatarService avatarService;
    private final SecurityContextRepository securityContextRepository;

    public UserController(
            UserService userService,
            AvatarService avatarService,
            SecurityContextRepository securityContextRepository
    ) {
        this.userService = userService;
        this.avatarService = avatarService;
        this.securityContextRepository = securityContextRepository;
    }

    @GetMapping("/csrf")
    public CsrfToken csrf(CsrfToken token) { return token; }

    private void requireOwner(Long id, Authentication authentication) {
        if (authentication == null || !id.toString().equals(authentication.getName())) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Access denied");
        }
    }

    @GetMapping("/{id}")
    public ResponseEntity<UserResponse> getUserById(
            @PathVariable Long id, Authentication authentication
    ) {
        requireOwner(id, authentication);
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
            @PathVariable Long id, Authentication authentication
    ) {
        requireOwner(id, authentication);
        return userService.findById(id)
                .map(UserParametersResponse::from)
                .map(ResponseEntity::ok)
                .orElseGet(() -> ResponseEntity.notFound().build());
    }

    @PutMapping("/{id}/parameters")
    public ResponseEntity<UserParametersResponse> updateParameters(
            @PathVariable Long id,
            @Valid @RequestBody UserParametersRequest request, Authentication authentication
    ) {
        requireOwner(id, authentication);
        var user = userService.updateParameters(id, request);

        return ResponseEntity.ok(
                UserParametersResponse.from(user)
        );
    }

    @PutMapping("/{id}/account")
    public ResponseEntity<UserResponse> updateAccount(
            @PathVariable Long id,
            @Valid @RequestBody UpdateAccountRequest request,
            Authentication authentication
    ) {
        requireOwner(id, authentication);
        return ResponseEntity.ok(UserResponse.from(userService.updateAccount(id, request)));
    }

    @PutMapping("/{id}/password")
    public ResponseEntity<Void> changePassword(
            @PathVariable Long id,
            @Valid @RequestBody ChangePasswordRequest request,
            Authentication authentication
    ) {
        requireOwner(id, authentication);
        userService.changePassword(id, request);
        return ResponseEntity.noContent().build();
    }

    @PostMapping(value = "/{id}/avatar", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<Map<String, String>> uploadAvatar(
            @PathVariable Long id,
            @RequestParam("file") MultipartFile file,
            Authentication authentication
    ) {
        requireOwner(id, authentication);
        String avatarUrl = avatarService.upload(id, file);
        return ResponseEntity.ok(Map.of("avatarUrl", avatarUrl));
    }

    @GetMapping(value = "/{id}/avatar", produces = {"image/jpeg", "image/png"})
    public ResponseEntity<byte[]> getAvatar(
            @PathVariable Long id,
            Authentication authentication
    ) {
        requireOwner(id, authentication);
        AvatarStorageService.AvatarContent avatar = avatarService.read(id);
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType(avatar.contentType()))
                .header(HttpHeaders.CONTENT_DISPOSITION, "inline")
                .header("X-Content-Type-Options", "nosniff")
                .header(HttpHeaders.CACHE_CONTROL, "private, max-age=300")
                .body(avatar.bytes());
    }

    @DeleteMapping("/{id}/avatar")
    public ResponseEntity<Void> deleteAvatar(
            @PathVariable Long id,
            Authentication authentication
    ) {
        requireOwner(id, authentication);
        avatarService.delete(id);
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/login")
    public ResponseEntity<UserResponse> login(
            @Valid @RequestBody UserLoginRequest request, HttpServletRequest servletRequest, HttpServletResponse response
    ) {
        var user = userService.login(request);
        // Rotate the session identifier after successful authentication.
        servletRequest.getSession(true);
        servletRequest.changeSessionId();
        new org.springframework.security.web.csrf.HttpSessionCsrfTokenRepository()
                .saveToken(null, servletRequest, response);
        var context = SecurityContextHolder.createEmptyContext();
        context.setAuthentication(UsernamePasswordAuthenticationToken.authenticated(
                user.getId().toString(), null, List.of()));
        SecurityContextHolder.setContext(context);
        securityContextRepository.saveContext(context, servletRequest, response);

        return ResponseEntity.ok(
                UserResponse.from(user)
        );
    }
}