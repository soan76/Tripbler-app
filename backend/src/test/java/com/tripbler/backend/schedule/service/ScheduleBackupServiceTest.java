package com.tripbler.backend.schedule.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoMoreInteractions;
import static org.mockito.Mockito.when;

import java.security.SecureRandom;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.mockito.InOrder;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.schedule.dto.ScheduleBackupCreateRequest;
import com.tripbler.backend.schedule.dto.ScheduleBackupSummary;
import com.tripbler.backend.schedule.entity.ScheduleBackup;
import com.tripbler.backend.schedule.entity.ScheduleBackupConsent;
import com.tripbler.backend.schedule.repository.ScheduleBackupConsentRepository;
import com.tripbler.backend.schedule.repository.ScheduleBackupListRow;
import com.tripbler.backend.schedule.repository.ScheduleBackupRepository;
import com.tripbler.backend.user.entity.User;
import com.tripbler.backend.user.repository.UserRepository;

import tools.jackson.databind.json.JsonMapper;

class ScheduleBackupServiceTest {

    private static final String SUBJECT = "7";
    private static final long USER_ID = 7L;
    private static final Instant NOW = Instant.parse("2026-12-03T10:00:00Z");
    private static final String PAYLOAD = "{\"version\":2,\"items\":[{\"title\":\"센소지\"}],\"archived\":[]}";
    private static final String LABEL = "오사카 · 3/2~3/5";

    private ScheduleBackupRepository backupRepository;
    private ScheduleBackupConsentRepository consentRepository;
    private UserRepository userRepository;
    private AuthRateLimiter rateLimiter;
    private ScheduleBackupCipher cipher;
    private ScheduleBackupService service;
    private User user;

    @BeforeEach
    void setUp() {
        backupRepository = mock(ScheduleBackupRepository.class);
        consentRepository = mock(ScheduleBackupConsentRepository.class);
        userRepository = mock(UserRepository.class);
        rateLimiter = mock(AuthRateLimiter.class);
        byte[] key = new byte[32];
        new SecureRandom().nextBytes(key);
        cipher = new ScheduleBackupCipher("1:" + Base64.getEncoder().encodeToString(key), "1");
        service = newService(cipher);

        user = mock(User.class);
        when(user.getId()).thenReturn(USER_ID);
        when(userRepository.getReferenceById(USER_ID)).thenReturn(user);
        when(userRepository.findById(USER_ID)).thenReturn(Optional.of(user));
        when(backupRepository.save(any())).thenAnswer(invocation -> invocation.getArgument(0));
        when(consentRepository.save(any())).thenAnswer(invocation -> invocation.getArgument(0));
    }

    private ScheduleBackupService newService(ScheduleBackupCipher withCipher) {
        return new ScheduleBackupService(
            backupRepository, consentRepository, userRepository, withCipher,
            new SchedulePayloadInspector(new JsonMapper()), rateLimiter,
            Clock.fixed(NOW, ZoneOffset.UTC)
        );
    }

    private void consented(int version) {
        when(consentRepository.findForUpdate(USER_ID))
            .thenReturn(Optional.of(new ScheduleBackupConsent(user, version, NOW)));
    }

    private ScheduleBackupCreateRequest request(UUID requestId) {
        return new ScheduleBackupCreateRequest(requestId, 2, PAYLOAD, "Android", null);
    }

    private ScheduleBackupCreateRequest labeled(UUID requestId, String label) {
        return new ScheduleBackupCreateRequest(requestId, 2, PAYLOAD, "Android", label);
    }

    private ScheduleBackup storedWithLabel(Instant createdAt, ScheduleBackupCipher labelCipher, String label) {
        ScheduleBackup backup = stored(createdAt);
        ScheduleBackupCipher.Encrypted encrypted = labelCipher.encryptLabel(label, USER_ID, backup.getPublicId());
        backup.attachLabel(encrypted.keyVersion(), encrypted.nonce(), encrypted.ciphertext());
        return backup;
    }

    // 저장된 행을 목록 조회 결과(원문 암호문 없음)로 바꾼다.
    private static ScheduleBackupListRow row(ScheduleBackup backup) {
        return new ScheduleBackupListRow(backup.getPublicId(), backup.getCreatedAt(), backup.getSchemaVersion(),
            backup.getItemCount(), backup.getArchivedCount(), backup.getSizeBytes(), backup.getDeviceLabel(),
            backup.getLabelKeyVersion(), backup.getLabelNonce(), backup.getLabelCiphertext());
    }

    private ScheduleBackup stored(Instant createdAt) {
        UUID publicId = UUID.randomUUID();
        ScheduleBackupCipher.Encrypted encrypted = cipher.encrypt(PAYLOAD, USER_ID, publicId);
        return new ScheduleBackup(publicId, user, UUID.randomUUID(), createdAt, 2, 1, 0, 10, null,
            encrypted.keyVersion(), encrypted.nonce(), encrypted.ciphertext());
    }

    @Test
    void 동의가_없으면_만들지_않고_403() {
        when(consentRepository.findForUpdate(USER_ID)).thenReturn(Optional.empty());

        assertError(() -> service.create(SUBJECT, request(UUID.randomUUID())),
            ErrorCode.SCHEDULE_BACKUP_CONSENT_REQUIRED);
        verify(backupRepository, never()).save(any());
    }

    @Test
    void 예전_문구_버전_동의는_동의_없음으로_본다() {
        consented(0);

        assertError(() -> service.create(SUBJECT, request(UUID.randomUUID())),
            ErrorCode.SCHEDULE_BACKUP_CONSENT_REQUIRED);
        assertThat(service.getConsent(SUBJECT).consented()).isFalse();
    }

    @Test
    void 원문을_암호화해_저장하고_개수와_크기를_남긴다() {
        consented(1);
        when(backupRepository.countByUserId(USER_ID)).thenReturn(0L);

        ScheduleBackupService.CreateResult result = service.create(SUBJECT, request(UUID.randomUUID()));

        ArgumentCaptor<ScheduleBackup> captor = ArgumentCaptor.forClass(ScheduleBackup.class);
        verify(backupRepository).save(captor.capture());
        ScheduleBackup saved = captor.getValue();
        assertThat(result.created()).isTrue();
        assertThat(result.response().replacedBackupId()).isNull();
        assertThat(saved.getItemCount()).isEqualTo(1);
        assertThat(saved.getDeviceLabel()).isEqualTo("Android");
        assertThat(saved.getCreatedAt()).isEqualTo(NOW);
        assertThat(new String(saved.getCiphertext(), java.nio.charset.StandardCharsets.UTF_8)).doesNotContain("센소지");
        assertThat(cipher.decrypt(new ScheduleBackupCipher.Encrypted(saved.getKeyVersion(), saved.getNonce(),
            saved.getCiphertext()), USER_ID, saved.getPublicId())).isEqualTo(PAYLOAD);
    }

    @Test
    void 이미_50개면_409이고_지우거나_저장하지_않는다() {
        consented(1);
        when(backupRepository.countByUserId(USER_ID)).thenReturn(50L);

        assertError(() -> service.create(SUBJECT, request(UUID.randomUUID())),
            ErrorCode.SCHEDULE_BACKUP_LIMIT_REACHED);
        verify(backupRepository, never()).delete(any());
        verify(backupRepository, never()).save(any());
    }

    @Test
    void 마흔아홉개면_하나도_지우지_않고_만든다() {
        consented(1);
        when(backupRepository.countByUserId(USER_ID)).thenReturn(49L);

        ScheduleBackupService.CreateResult result = service.create(SUBJECT, request(UUID.randomUUID()));

        assertThat(result.created()).isTrue();
        assertThat(result.response().replacedBackupId()).isNull();
        verify(backupRepository, never()).delete(any());
    }

    @Test
    void 같은_requestId_중복은_50개여도_기존_백업을_돌려준다() {
        consented(1);
        ScheduleBackup existing = stored(NOW.minusSeconds(10));
        UUID requestId = UUID.randomUUID();
        when(backupRepository.findByUserIdAndRequestId(USER_ID, requestId)).thenReturn(Optional.of(existing));
        when(backupRepository.countByUserId(USER_ID)).thenReturn(50L);

        ScheduleBackupService.CreateResult result = service.create(SUBJECT, request(requestId));

        assertThat(result.created()).isFalse();
        assertThat(result.response().backup().backupId()).isEqualTo(existing.getPublicId());
        verify(backupRepository, never()).save(any());
    }

    @Test
    void 같은_requestId로_다시_보내면_새로_만들지_않는다() {
        consented(1);
        ScheduleBackup existing = stored(NOW.minusSeconds(10));
        UUID requestId = UUID.randomUUID();
        when(backupRepository.findByUserIdAndRequestId(USER_ID, requestId)).thenReturn(Optional.of(existing));

        ScheduleBackupService.CreateResult result = service.create(SUBJECT, request(requestId));

        assertThat(result.created()).isFalse();
        assertThat(result.response().backup().backupId()).isEqualTo(existing.getPublicId());
        verify(backupRepository, never()).save(any());
        verify(backupRepository, never()).delete(any());
    }

    @Test
    void 키가_없으면_503이고_동의도_확인하지_않는다() {
        ScheduleBackupService disabled = newService(new ScheduleBackupCipher("", ""));

        assertError(() -> disabled.create(SUBJECT, request(UUID.randomUUID())), ErrorCode.SCHEDULE_BACKUP_UNAVAILABLE);
        verify(consentRepository, never()).findForUpdate(any());
    }

    @Test
    void 내려받으면_원문_그대로_돌려준다() {
        ScheduleBackup backup = stored(NOW);
        when(backupRepository.findByUserIdAndPublicId(USER_ID, backup.getPublicId())).thenReturn(Optional.of(backup));

        assertThat(service.get(SUBJECT, backup.getPublicId().toString()).payload()).isEqualTo(PAYLOAD);
    }

    @Test
    void 남의_것_없는_것_형식이_틀린_id는_모두_404() {
        when(backupRepository.findByUserIdAndPublicId(eq(USER_ID), any())).thenReturn(Optional.empty());

        assertError(() -> service.get(SUBJECT, UUID.randomUUID().toString()), ErrorCode.SCHEDULE_BACKUP_NOT_FOUND);
        assertError(() -> service.get(SUBJECT, "1"), ErrorCode.SCHEDULE_BACKUP_NOT_FOUND);
        assertError(() -> service.delete(SUBJECT, "../x"), ErrorCode.SCHEDULE_BACKUP_NOT_FOUND);
    }

    // 만들기의 교체(가장 오래된 것 삭제)와 같은 행을 동시에 지우면 한쪽이 0행 삭제로 500이 났다(추정).
    // 삭제도 만들기처럼 동의 행 잠금으로 줄 세우고, 엔티티를 읽지 않고 사용자 조건을 건 쿼리로 지운다.
    @Test
    void 하나_삭제는_동의_행을_잠근_뒤_사용자_조건으로_지운다() {
        UUID publicId = UUID.randomUUID();
        when(backupRepository.deleteByUserIdAndPublicId(USER_ID, publicId)).thenReturn(1);

        service.delete(SUBJECT, publicId.toString());

        InOrder order = inOrder(consentRepository, backupRepository);
        order.verify(consentRepository).findForUpdate(USER_ID);
        order.verify(backupRepository).deleteByUserIdAndPublicId(USER_ID, publicId);
        verify(backupRepository, never()).delete(any());
        verify(backupRepository, never()).findByUserIdAndPublicId(any(), any());
    }

    @Test
    void 지울_행이_없으면_404() {
        UUID publicId = UUID.randomUUID();
        when(consentRepository.findForUpdate(USER_ID)).thenReturn(Optional.empty());
        when(backupRepository.deleteByUserIdAndPublicId(USER_ID, publicId)).thenReturn(0);

        assertError(() -> service.delete(SUBJECT, publicId.toString()), ErrorCode.SCHEDULE_BACKUP_NOT_FOUND);
    }

    @Test
    void 동의는_지금_문구_버전만_받는다() {
        assertError(() -> service.giveConsent(SUBJECT, 2), ErrorCode.INVALID_CONSENT_VERSION);
        verify(consentRepository, never()).save(any());
    }

    @Test
    void 처음_동의하면_버전과_시각을_기록한다() {
        when(consentRepository.findForUpdate(USER_ID)).thenReturn(Optional.empty());

        var response = service.giveConsent(SUBJECT, 1);

        assertThat(response.consented()).isTrue();
        assertThat(response.consentVersion()).isEqualTo(1);
        assertThat(response.consentedAt()).isEqualTo(NOW);
        verify(consentRepository).save(any());
    }

    @Test
    void 동의_철회는_백업과_동의를_모두_지운다() {
        service.withdrawConsent(SUBJECT);

        verify(backupRepository).deleteAllByUserId(USER_ID);
        verify(consentRepository).deleteAllByUserId(USER_ID);
    }

    @Test
    void 한도를_넘으면_조회하지_않는다() {
        doThrow(new TooManyRequestsException(30)).when(rateLimiter).acquireAll(eq(SUBJECT), anyList());

        assertThatThrownBy(() -> service.list(SUBJECT)).isInstanceOf(TooManyRequestsException.class);
        verify(backupRepository, never()).findListRowsByUserId(any());
    }

    @Test
    void 이름을_암호화해_저장하고_응답에는_원래_이름을_준다() {
        consented(1);

        ScheduleBackupService.CreateResult result = service.create(SUBJECT, labeled(UUID.randomUUID(), LABEL));

        ArgumentCaptor<ScheduleBackup> captor = ArgumentCaptor.forClass(ScheduleBackup.class);
        verify(backupRepository).save(captor.capture());
        ScheduleBackup saved = captor.getValue();
        assertThat(result.response().backup().label()).isEqualTo(LABEL);
        assertThat(saved.getLabelKeyVersion()).isEqualTo(1);
        assertThat(saved.getLabelNonce()).hasSize(12);
        assertThat(new String(saved.getLabelCiphertext(), java.nio.charset.StandardCharsets.UTF_8))
            .doesNotContain("오사카");
        assertThat(cipher.decryptLabel(new ScheduleBackupCipher.Encrypted(saved.getLabelKeyVersion(),
            saved.getLabelNonce(), saved.getLabelCiphertext()), USER_ID, saved.getPublicId())).isEqualTo(LABEL);
    }

    @Test
    void 이름이_없으면_이름_열을_비우고_응답도_null() {
        consented(1);

        ScheduleBackupService.CreateResult result = service.create(SUBJECT, request(UUID.randomUUID()));

        ArgumentCaptor<ScheduleBackup> captor = ArgumentCaptor.forClass(ScheduleBackup.class);
        verify(backupRepository).save(captor.capture());
        assertThat(result.response().backup().label()).isNull();
        assertThat(captor.getValue().getLabelKeyVersion()).isNull();
        assertThat(captor.getValue().getLabelNonce()).isNull();
        assertThat(captor.getValue().getLabelCiphertext()).isNull();
    }

    @Test
    void 목록은_이름을_복호화하고_없으면_null() {
        ScheduleBackup labeled = storedWithLabel(NOW, cipher, LABEL);
        ScheduleBackup unlabeled = stored(NOW.minusSeconds(10));
        when(backupRepository.findListRowsByUserId(USER_ID)).thenReturn(List.of(row(labeled), row(unlabeled)));

        var backups = service.list(SUBJECT).backups();

        assertThat(backups).extracting(b -> b.label()).containsExactly(LABEL, null);
    }

    // 목록은 원문 암호문을 읽지 않는 열 조회 하나만 쓰고, 엔티티(원문 포함) 조회는 부르지 않는다.
    // 응답 필드와 순서는 조회 결과 그대로다.
    @Test
    void 목록은_원문을_읽지_않는_열_조회만_쓰고_필드와_순서를_유지한다() {
        ScheduleBackup newer = storedWithLabel(NOW, cipher, LABEL);
        ScheduleBackup older = new ScheduleBackup(UUID.randomUUID(), user, UUID.randomUUID(), NOW.minusSeconds(60),
            3, 4, 2, 321, "iOS", 1, new byte[12], new byte[16]);
        when(backupRepository.findListRowsByUserId(USER_ID)).thenReturn(List.of(row(newer), row(older)));

        var response = service.list(SUBJECT);

        verify(backupRepository).findListRowsByUserId(USER_ID);
        verifyNoMoreInteractions(backupRepository);
        assertThat(response.maxBackups()).isEqualTo(ScheduleBackupPolicy.MAX_BACKUPS);
        assertThat(response.backups()).containsExactly(
            new ScheduleBackupSummary(newer.getPublicId(), NOW, 2, 1, 0, 10, null, LABEL),
            new ScheduleBackupSummary(older.getPublicId(), NOW.minusSeconds(60), 3, 4, 2, 321, "iOS", null)
        );
    }

    @Test
    void 이름_복호화가_실패하면_그_항목만_null이고_목록은_성공한다() {
        byte[] otherKey = new byte[32];
        new SecureRandom().nextBytes(otherKey);
        ScheduleBackupCipher removedKey = new ScheduleBackupCipher("2:" + Base64.getEncoder().encodeToString(otherKey), "2");
        ScheduleBackup unreadable = storedWithLabel(NOW, removedKey, LABEL);
        ScheduleBackup readable = storedWithLabel(NOW.minusSeconds(10), cipher, "교토");
        when(backupRepository.findListRowsByUserId(USER_ID)).thenReturn(List.of(row(unreadable), row(readable)));

        var backups = service.list(SUBJECT).backups();

        assertThat(backups).extracting(b -> b.label()).containsExactly(null, "교토");
    }

    @Test
    void 내려받기도_이름을_준다() {
        ScheduleBackup backup = storedWithLabel(NOW, cipher, LABEL);
        when(backupRepository.findByUserIdAndPublicId(USER_ID, backup.getPublicId())).thenReturn(Optional.of(backup));

        var detail = service.get(SUBJECT, backup.getPublicId().toString());

        assertThat(detail.backup().label()).isEqualTo(LABEL);
        assertThat(detail.payload()).isEqualTo(PAYLOAD);
    }

    @Test
    void 같은_requestId_중복은_저장된_이름을_그대로_돌려준다() {
        consented(1);
        ScheduleBackup existing = storedWithLabel(NOW.minusSeconds(10), cipher, LABEL);
        UUID requestId = UUID.randomUUID();
        when(backupRepository.findByUserIdAndRequestId(USER_ID, requestId)).thenReturn(Optional.of(existing));

        ScheduleBackupService.CreateResult result = service.create(SUBJECT, labeled(requestId, "다른 이름"));

        assertThat(result.created()).isFalse();
        assertThat(result.response().backup().label()).isEqualTo(LABEL);
        verify(backupRepository, never()).save(any());
    }

    private static void assertError(org.assertj.core.api.ThrowableAssert.ThrowingCallable call, ErrorCode code) {
        assertThatThrownBy(call)
            .isInstanceOf(BusinessException.class)
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(code);
    }
}
