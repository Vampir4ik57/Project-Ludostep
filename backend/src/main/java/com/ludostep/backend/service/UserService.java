package com.ludostep.backend.service;

import com.ludostep.backend.dto.ChangePasswordRequest;
import com.ludostep.backend.dto.UpdateAccountRequest;
import com.ludostep.backend.dto.UserLoginRequest;
import com.ludostep.backend.dto.UserParametersRequest;
import com.ludostep.backend.dto.UserRegistrationRequest;
import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.util.Locale;
import java.util.Optional;

@Service
public class UserService {

    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final WelcomeGiftService welcomeGifts;
    private final RouteService routes;

    public UserService(
            UserRepository userRepository,
            PasswordEncoder passwordEncoder,
            WelcomeGiftService welcomeGifts,
            RouteService routes
    ) {
        this.userRepository = userRepository;
        this.passwordEncoder = passwordEncoder;
        this.welcomeGifts = welcomeGifts;
        this.routes = routes;
    }

    public Optional<User> findById(Long id) {
        return userRepository.findById(id);
    }

    @Transactional
    public User register(UserRegistrationRequest request) {
        String username = normalizeUsername(request.username());
        String email = request.email().trim().toLowerCase(Locale.ROOT);

        if (userRepository.existsByUsernameIgnoreCase(username)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Username is already taken");
        }
        if (userRepository.existsByEmail(email)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Email is already registered");
        }

        String displayName = request.displayName() == null
                ? null
                : request.displayName().trim();
        if (displayName != null && displayName.isEmpty()) {
            displayName = null;
        }

        User user = new User();
        user.setUsername(username);
        user.setDisplayName(displayName);
        user.setEmail(email);
        user.setPasswordHash(passwordEncoder.encode(request.password()));
        user.setBirthDate(request.birthDate());
        user.setGender(request.gender());

        final User saved;
        try {
            // Flush here so username/email constraint violations are translated
            // before a welcome gift is granted.
            saved = userRepository.saveAndFlush(user);
        } catch (DataIntegrityViolationException exception) {
            // The database unique indexes are the final protection against two
            // simultaneous registrations claiming the same login or email.
            throw new ResponseStatusException(
                    HttpStatus.CONFLICT,
                    "Username or email is already in use",
                    exception
            );
        }

        // The user row and gift are part of the same transaction. The unique
        // welcome_gifts.user_id key prevents a repeated grant.
        welcomeGifts.grantToNewUser(saved.getId());
        routes.reconcile(saved.getId());
        return saved;
    }

    private String normalizeUsername(String rawUsername) {
        if (rawUsername == null || rawUsername.isBlank()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Username is required");
        }
        String username = rawUsername.trim().toLowerCase(Locale.ROOT);
        if (username.length() < 3 || username.length() > 50
                || !username.matches("[\\p{L}\\p{N}_.-]+")) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid username");
        }
        return username;
    }

    @Transactional
    public User updateParameters(Long id, UserParametersRequest request) {
        User user = userRepository.findById(id)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "User not found"));

        user.setHeightCm(request.heightCm());
        user.setWeightKg(request.weightKg());
        user.setBirthDate(request.birthDate());
        user.setGender(request.gender());
        return userRepository.save(user);
    }

    @Transactional
    public User updateAccount(Long id, UpdateAccountRequest request) {
        User user = userRepository.findById(id)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "User not found"));

        String displayName = request.displayName().trim();
        String email = request.email().trim().toLowerCase(Locale.ROOT);
        if (userRepository.existsByEmailAndIdNot(email, id)) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Email is already registered");
        }

        user.setDisplayName(displayName);
        user.setEmail(email);
        return userRepository.save(user);
    }

    @Transactional
    public void changePassword(Long id, ChangePasswordRequest request) {
        User user = userRepository.findById(id)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "User not found"));

        if (!passwordEncoder.matches(request.currentPassword(), user.getPasswordHash())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Current password is incorrect");
        }
        if (passwordEncoder.matches(request.newPassword(), user.getPasswordHash())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "New password must be different");
        }

        user.setPasswordHash(passwordEncoder.encode(request.newPassword()));
        userRepository.save(user);
    }

    @Transactional
    public User login(UserLoginRequest request) {
        String identifier = request.identifier().trim().toLowerCase(Locale.ROOT);
        Optional<User> result = identifier.contains("@")
                ? userRepository.findByEmail(identifier)
                : userRepository.findByUsernameIgnoreCase(identifier);

        User user = result.orElseThrow(() -> new ResponseStatusException(
                HttpStatus.UNAUTHORIZED, "Invalid email/username or password"));

        if (!passwordEncoder.matches(request.password(), user.getPasswordHash())) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid email/username or password");
        }

        routes.reconcile(user.getId());
        user.setDateLastLogin(Instant.now());
        return userRepository.save(user);
    }
}
