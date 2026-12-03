package com.tripbler.backend.schedule.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.security.SecureRandom;
import java.util.Base64;
import java.util.UUID;

import org.junit.jupiter.api.Test;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;

// 키는 테스트 안에서 매번 난수로 만든다(실제 키를 쓰거나 적지 않는다).
class ScheduleBackupCipherTest {

    private static final UUID BACKUP_ID = UUID.randomUUID();
    private static final String PAYLOAD = "{\"version\":2,\"items\":[{\"title\":\"루브르 박물관\"}]}";

    private static String randomKey() {
        byte[] bytes = new byte[32];
        new SecureRandom().nextBytes(bytes);
        return Base64.getEncoder().encodeToString(bytes);
    }

    @Test
    void 암호화한_원문을_같은_사용자와_백업으로_되돌린다() {
        ScheduleBackupCipher cipher = new ScheduleBackupCipher("1:" + randomKey(), "1");

        ScheduleBackupCipher.Encrypted encrypted = cipher.encrypt(PAYLOAD, 7L, BACKUP_ID);

        assertThat(encrypted.keyVersion()).isEqualTo(1);
        assertThat(encrypted.nonce()).hasSize(12);
        assertThat(new String(encrypted.ciphertext())).doesNotContain("루브르");
        assertThat(cipher.decrypt(encrypted, 7L, BACKUP_ID)).isEqualTo(PAYLOAD);
    }

    @Test
    void 같은_원문도_매번_다른_nonce와_암호문이다() {
        ScheduleBackupCipher cipher = new ScheduleBackupCipher("1:" + randomKey(), "1");

        ScheduleBackupCipher.Encrypted first = cipher.encrypt(PAYLOAD, 7L, BACKUP_ID);
        ScheduleBackupCipher.Encrypted second = cipher.encrypt(PAYLOAD, 7L, BACKUP_ID);

        assertThat(first.nonce()).isNotEqualTo(second.nonce());
        assertThat(first.ciphertext()).isNotEqualTo(second.ciphertext());
    }

    @Test
    void 다른_사용자나_다른_백업으로_옮긴_암호문은_읽지_못한다() {
        ScheduleBackupCipher cipher = new ScheduleBackupCipher("1:" + randomKey(), "1");
        ScheduleBackupCipher.Encrypted encrypted = cipher.encrypt(PAYLOAD, 7L, BACKUP_ID);

        assertUnreadable(() -> cipher.decrypt(encrypted, 8L, BACKUP_ID));
        assertUnreadable(() -> cipher.decrypt(encrypted, 7L, UUID.randomUUID()));
    }

    @Test
    void 키를_바꿔도_예전_키_번호의_백업을_읽는다() {
        String oldKey = randomKey();
        ScheduleBackupCipher before = new ScheduleBackupCipher("1:" + oldKey, "1");
        ScheduleBackupCipher.Encrypted old = before.encrypt(PAYLOAD, 7L, BACKUP_ID);

        ScheduleBackupCipher after = new ScheduleBackupCipher("1:" + oldKey + ", 2:" + randomKey(), "2");

        assertThat(after.encrypt(PAYLOAD, 7L, BACKUP_ID).keyVersion()).isEqualTo(2);
        assertThat(after.decrypt(old, 7L, BACKUP_ID)).isEqualTo(PAYLOAD);
    }

    @Test
    void 예전_키를_지우면_그_키의_백업은_읽지_못한다() {
        ScheduleBackupCipher before = new ScheduleBackupCipher("1:" + randomKey(), "1");
        ScheduleBackupCipher.Encrypted old = before.encrypt(PAYLOAD, 7L, BACKUP_ID);

        ScheduleBackupCipher after = new ScheduleBackupCipher("2:" + randomKey(), "2");

        assertUnreadable(() -> after.decrypt(old, 7L, BACKUP_ID));
    }

    @Test
    void 다른_키로는_읽지_못한다() {
        ScheduleBackupCipher.Encrypted encrypted =
            new ScheduleBackupCipher("1:" + randomKey(), "1").encrypt(PAYLOAD, 7L, BACKUP_ID);

        assertUnreadable(() -> new ScheduleBackupCipher("1:" + randomKey(), "1").decrypt(encrypted, 7L, BACKUP_ID));
    }

    @Test
    void 키가_없으면_쓸_수_없고_503이다() {
        ScheduleBackupCipher cipher = new ScheduleBackupCipher("", "");

        assertThat(cipher.isAvailable()).isFalse();
        assertThatThrownBy(() -> cipher.encrypt(PAYLOAD, 7L, BACKUP_ID))
            .isInstanceOf(BusinessException.class)
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.SCHEDULE_BACKUP_UNAVAILABLE);
    }

    @Test
    void 키_설정이_틀리면_쓸_수_없다() {
        String key = randomKey();
        String shortKey = Base64.getEncoder().encodeToString(new byte[16]);

        assertThat(new ScheduleBackupCipher("1:" + shortKey, "1").isAvailable()).isFalse();
        assertThat(new ScheduleBackupCipher("1:not-base64!", "1").isAvailable()).isFalse();
        assertThat(new ScheduleBackupCipher("1:" + key + ",1:" + randomKey(), "1").isAvailable()).isFalse();
        assertThat(new ScheduleBackupCipher(key, "1").isAvailable()).isFalse();
        assertThat(new ScheduleBackupCipher("1:" + key, "2").isAvailable()).isFalse();
        assertThat(new ScheduleBackupCipher("1:" + key, "").isAvailable()).isFalse();
        assertThat(new ScheduleBackupCipher("0:" + key, "0").isAvailable()).isFalse();
    }

    private static void assertUnreadable(org.assertj.core.api.ThrowableAssert.ThrowingCallable call) {
        assertThatThrownBy(call)
            .isInstanceOf(BusinessException.class)
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.SCHEDULE_BACKUP_UNREADABLE);
    }
}
