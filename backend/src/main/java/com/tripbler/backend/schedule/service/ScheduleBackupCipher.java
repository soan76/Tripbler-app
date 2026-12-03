package com.tripbler.backend.schedule.service;

import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

import javax.crypto.Cipher;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;

// 일정 백업 원문을 AES-256-GCM으로 암호화한다(docs/schedule-backup-api.md 4-1).
//
// 키는 환경 변수로만 받는다: SCHEDULE_BACKUP_ENCRYPTION_KEYS="1:<base64 32바이트>,2:<…>",
// SCHEDULE_BACKUP_ACTIVE_KEY_VERSION=2. 새 백업은 현재 키로 쓰고, 예전 백업은 저장된 키 번호의 키로 읽는다.
// 키가 없거나 형식이 틀리면 서버는 뜨고 이 기능만 503이다. 키 값·원문·복호화 결과는 로그에 남기지 않는다.
@Component
public class ScheduleBackupCipher {

    private static final Logger log = LoggerFactory.getLogger(ScheduleBackupCipher.class);

    private static final String TRANSFORMATION = "AES/GCM/NoPadding";
    private static final int KEY_BYTES = 32;
    private static final int NONCE_BYTES = 12;
    private static final int TAG_BITS = 128;
    private static final int MAX_KEY_VERSION = 9999;

    // 암호문을 다른 사용자·다른 백업 행으로 옮겨 붙이면 복호화가 실패하게 하는 추가 인증 데이터의 접두사.
    private static final String AAD_PREFIX = "tripbler.schedule-backup.v1:";

    private final SecureRandom random = new SecureRandom();
    private final Map<Integer, SecretKey> keys;
    private final int activeKeyVersion;

    public ScheduleBackupCipher(
        @Value("${schedule-backup.encryption.keys:}") String keysSetting,
        @Value("${schedule-backup.encryption.active-key-version:}") String activeSetting
    ) {
        Map<Integer, SecretKey> parsed = parseKeys(keysSetting);
        Integer active = parseVersion(activeSetting);

        if (parsed == null || active == null || !parsed.containsKey(active)) {
            if (isBlank(keysSetting) && isBlank(activeSetting)) {
                log.warn("Schedule backup encryption key is not configured; schedule backup API is disabled");
            } else {
                // 어떤 값이 틀렸는지는 적지 않는다(키 일부가 로그에 남지 않게).
                log.error("Schedule backup encryption key setting is invalid; schedule backup API is disabled");
            }
            this.keys = Map.of();
            this.activeKeyVersion = 0;
            return;
        }

        this.keys = Collections.unmodifiableMap(parsed);
        this.activeKeyVersion = active;
    }

    public boolean isAvailable() {
        return activeKeyVersion > 0;
    }

    public Encrypted encrypt(String plaintext, long userId, UUID publicId) {
        requireAvailable();

        byte[] nonce = new byte[NONCE_BYTES];
        random.nextBytes(nonce);

        try {
            Cipher cipher = Cipher.getInstance(TRANSFORMATION);
            cipher.init(
                Cipher.ENCRYPT_MODE,
                keys.get(activeKeyVersion),
                new GCMParameterSpec(TAG_BITS, nonce)
            );
            cipher.updateAAD(aad(userId, publicId));
            byte[] ciphertext = cipher.doFinal(plaintext.getBytes(StandardCharsets.UTF_8));
            return new Encrypted(activeKeyVersion, nonce, ciphertext);
        } catch (GeneralSecurityException exception) {
            log.error("Schedule backup encryption failed: {}", exception.getClass().getSimpleName());
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_UNAVAILABLE);
        }
    }

    // 키 번호가 없거나(키를 지움) 암호문·nonce가 틀리면 500 SCHEDULE_BACKUP_UNREADABLE. 백업은 지우지 않는다.
    public String decrypt(Encrypted encrypted, long userId, UUID publicId) {
        requireAvailable();

        SecretKey key = keys.get(encrypted.keyVersion());
        if (key == null) {
            log.warn("Schedule backup key version is not configured: keyVersion={}", encrypted.keyVersion());
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_UNREADABLE);
        }

        try {
            Cipher cipher = Cipher.getInstance(TRANSFORMATION);
            cipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(TAG_BITS, encrypted.nonce()));
            cipher.updateAAD(aad(userId, publicId));
            byte[] plaintext = cipher.doFinal(encrypted.ciphertext());
            return new String(plaintext, StandardCharsets.UTF_8);
        } catch (GeneralSecurityException | IllegalArgumentException exception) {
            log.warn(
                "Schedule backup decryption failed: keyVersion={}, error={}",
                encrypted.keyVersion(),
                exception.getClass().getSimpleName()
            );
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_UNREADABLE);
        }
    }

    private void requireAvailable() {
        if (!isAvailable()) {
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_UNAVAILABLE);
        }
    }

    private static byte[] aad(long userId, UUID publicId) {
        return (AAD_PREFIX + userId + ":" + publicId).getBytes(StandardCharsets.UTF_8);
    }

    // "1:<base64>,2:<base64>". 하나라도 틀리면(번호 겹침, 32바이트 아님, base64 아님) null.
    private static Map<Integer, SecretKey> parseKeys(String setting) {
        if (isBlank(setting)) {
            return null;
        }

        Map<Integer, SecretKey> result = new HashMap<>();
        for (String entry : setting.split(",")) {
            String trimmed = entry.strip();
            int colon = trimmed.indexOf(':');
            if (colon <= 0) {
                return null;
            }

            Integer version = parseVersion(trimmed.substring(0, colon));
            byte[] keyBytes;
            try {
                keyBytes = Base64.getDecoder().decode(trimmed.substring(colon + 1).strip());
            } catch (IllegalArgumentException exception) {
                return null;
            }

            if (version == null || keyBytes.length != KEY_BYTES || result.containsKey(version)) {
                return null;
            }
            result.put(version, new SecretKeySpec(keyBytes, "AES"));
        }
        return result;
    }

    private static Integer parseVersion(String value) {
        if (isBlank(value)) {
            return null;
        }
        try {
            int version = Integer.parseInt(value.strip());
            return version >= 1 && version <= MAX_KEY_VERSION ? version : null;
        } catch (NumberFormatException exception) {
            return null;
        }
    }

    private static boolean isBlank(String value) {
        return value == null || value.isBlank();
    }

    public record Encrypted(int keyVersion, byte[] nonce, byte[] ciphertext) {
    }
}
