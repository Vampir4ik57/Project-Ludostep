package com.ludostep.backend.service;

import com.ludostep.backend.entity.User;
import com.ludostep.backend.repository.UserRepository;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.web.multipart.MultipartFile;
import org.springframework.web.server.ResponseStatusException;

@Service
public class AvatarService {

    private final UserRepository userRepository;
    private final AvatarStorageService storageService;

    public AvatarService(UserRepository userRepository, AvatarStorageService storageService) {
        this.userRepository = userRepository;
        this.storageService = storageService;
    }

    @Transactional
    public String upload(Long userId, MultipartFile file) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "User not found"));

        String newKey = storageService.store(file);
        String oldKey = user.getAvatarStorageKey();
        user.setAvatarStorageKey(newKey);

        // Register cleanup before saving: if persistence or transaction commit fails,
        // remove the newly written file and keep the old avatar untouched.
        TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
            @Override
            public void afterCompletion(int status) {
                if (status == TransactionSynchronization.STATUS_COMMITTED) {
                    if (oldKey != null && !oldKey.equals(newKey)) storageService.delete(oldKey);
                } else {
                    storageService.delete(newKey);
                }
            }
        });

        userRepository.save(user);
        return "/api/users/" + userId + "/avatar";
    }

    @Transactional
    public void delete(Long userId) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "User not found"));

        String oldKey = user.getAvatarStorageKey();
        if (oldKey == null || oldKey.isBlank()) {
            return;
        }

        user.setAvatarStorageKey(null);
        userRepository.save(user);

        // Delete the physical file only after the database transaction commits.
        TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
            @Override
            public void afterCompletion(int status) {
                if (status == TransactionSynchronization.STATUS_COMMITTED) {
                    storageService.delete(oldKey);
                }
            }
        });
    }

    @Transactional(readOnly = true)
    public AvatarStorageService.AvatarContent read(Long userId) {
        User user = userRepository.findById(userId)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "User not found"));
        if (user.getAvatarStorageKey() == null || user.getAvatarStorageKey().isBlank()) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Avatar not found");
        }
        return storageService.read(user.getAvatarStorageKey());
    }
}
