package com.tripbler.backend.schedule.repository;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.tuple;

import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.List;
import java.util.UUID;

import jakarta.persistence.EntityManager;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.transaction.annotation.Transactional;

import com.tripbler.backend.auth.service.AccountDeletionService;
import com.tripbler.backend.schedule.dto.ScheduleBackupCreateRequest;
import com.tripbler.backend.schedule.dto.ScheduleBackupSummary;
import com.tripbler.backend.schedule.entity.ScheduleBackup;
import com.tripbler.backend.schedule.service.ScheduleBackupService;
import com.tripbler.backend.user.entity.User;
import com.tripbler.backend.user.repository.UserRepository;

// 실제 PostgreSQL로 테이블·FK·bytea·교체·탈퇴 삭제를 확인한다. 이 환경에서는 SPRING_DATASOURCE_PASSWORD가
// 있어야 돈다(다른 DB 테스트와 같음). 암호화 키는 테스트마다 난수로 만든다.
@SpringBootTest
@Transactional
class ScheduleBackupPersistenceTest {

    private static final String PAYLOAD = "{\"version\":2,\"items\":[{\"title\":\"도쿄 스카이트리\"}],\"archived\":[]}";

    @DynamicPropertySource
    static void encryptionKey(DynamicPropertyRegistry registry) {
        byte[] key = new byte[32];
        new SecureRandom().nextBytes(key);
        String encoded = Base64.getEncoder().encodeToString(key);
        registry.add("schedule-backup.encryption.keys", () -> "1:" + encoded);
        registry.add("schedule-backup.encryption.active-key-version", () -> "1");
    }

    @Autowired
    private ScheduleBackupService service;

    @Autowired
    private ScheduleBackupRepository backupRepository;

    @Autowired
    private ScheduleBackupConsentRepository consentRepository;

    @Autowired
    private UserRepository userRepository;

    @Autowired
    private AccountDeletionService accountDeletionService;

    @Autowired
    private EntityManager entityManager;

    private String newUser() {
        String unique = UUID.randomUUID().toString().substring(0, 8);
        User user = userRepository.save(new User("backup-" + unique, "백업" + unique, "encoded-test-password"));
        return String.valueOf(user.getId());
    }

    private ScheduleBackupService.CreateResult create(String subject) {
        return service.create(subject, new ScheduleBackupCreateRequest(UUID.randomUUID(), 2, PAYLOAD, "iOS", null));
    }

    @Test
    void 저장한_원문을_그대로_내려받고_여러_개를_모두_보관한다() {
        String subject = newUser();
        service.giveConsent(subject, 1);

        create(subject);
        create(subject);
        create(subject);
        ScheduleBackupService.CreateResult fourth = create(subject);

        assertThat(fourth.response().replacedBackupId()).isNull();
        assertThat(service.list(subject).backups()).hasSize(4);
        assertThat(service.get(subject, fourth.response().backup().backupId().toString()).payload())
            .isEqualTo(PAYLOAD);
    }

    @Test
    void 다른_사용자의_백업은_보이지_않는다() {
        String owner = newUser();
        String other = newUser();
        service.giveConsent(owner, 1);
        UUID backupId = create(owner).response().backup().backupId();

        assertThat(service.list(other).backups()).isEmpty();
        assertThat(backupRepository.findByUserIdAndPublicId(Long.valueOf(other), backupId)).isEmpty();
    }

    @Test
    void 탈퇴하면_백업과_동의가_함께_지워진다() {
        String subject = newUser();
        service.giveConsent(subject, 1);
        create(subject);

        accountDeletionService.deleteAccount(Long.valueOf(subject));

        assertThat(backupRepository.findAllByUserIdOrderByCreatedAtAscIdAsc(Long.valueOf(subject))).isEmpty();
        assertThat(consentRepository.findById(Long.valueOf(subject))).isEmpty();
    }

    @Test
    void 동의를_철회하면_백업이_모두_지워진다() {
        String subject = newUser();
        service.giveConsent(subject, 1);
        create(subject);
        create(subject);

        service.withdrawConsent(subject);

        assertThat(service.list(subject).backups()).isEmpty();
        assertThat(service.getConsent(subject).consented()).isFalse();
    }

    @Test
    void 기록_이름은_암호문으로만_저장하고_목록과_내려받기에서_되돌린다() {
        String subject = newUser();
        service.giveConsent(subject, 1);
        String label = "오사카 · 3/2~3/5";

        UUID labeledId = service.create(subject,
            new ScheduleBackupCreateRequest(UUID.randomUUID(), 2, PAYLOAD, "iOS", label))
            .response().backup().backupId();
        UUID unlabeledId = create(subject).response().backup().backupId();
        // 영속성 컨텍스트를 비워 DB에서 다시 읽는다.
        entityManager.flush();
        entityManager.clear();

        ScheduleBackup stored = backupRepository.findByUserIdAndPublicId(Long.valueOf(subject), labeledId).orElseThrow();
        assertThat(stored.getLabelKeyVersion()).isEqualTo(1);
        assertThat(stored.getLabelNonce()).hasSize(12);
        assertThat(new String(stored.getLabelCiphertext(), StandardCharsets.UTF_8)).doesNotContain("오사카");
        assertThat(backupRepository.findByUserIdAndPublicId(Long.valueOf(subject), unlabeledId).orElseThrow()
            .getLabelCiphertext()).isNull();

        assertThat(service.list(subject).backups())
            .extracting(ScheduleBackupSummary::backupId, ScheduleBackupSummary::label)
            .containsExactlyInAnyOrder(tuple(labeledId, label), tuple(unlabeledId, null));
        assertThat(service.get(subject, labeledId.toString()).backup().label()).isEqualTo(label);
    }

    // 목록 조회는 원문 암호문 없이 목록 열과 이름 열 3개만, 새 것부터, 내 기록만 돌려준다(JPQL 생성자 조회가 실제 DB에서 도는지).
    @Test
    void 목록_열_조회는_내_기록만_새_것부터_이름_열과_함께_돌려준다() {
        String subject = newUser();
        String other = newUser();
        service.giveConsent(subject, 1);
        service.giveConsent(other, 1);
        UUID first = create(subject).response().backup().backupId();
        UUID labeled = service.create(subject,
            new ScheduleBackupCreateRequest(UUID.randomUUID(), 2, PAYLOAD, "iOS", "교토"))
            .response().backup().backupId();
        create(other);
        entityManager.flush();
        entityManager.clear();

        List<ScheduleBackupListRow> rows = backupRepository.findListRowsByUserId(Long.valueOf(subject));

        assertThat(rows).extracting(ScheduleBackupListRow::publicId).containsExactly(labeled, first);
        ScheduleBackupListRow newest = rows.get(0);
        assertThat(newest.schemaVersion()).isEqualTo(2);
        assertThat(newest.itemCount()).isEqualTo(1);
        assertThat(newest.sizeBytes()).isEqualTo(PAYLOAD.getBytes(StandardCharsets.UTF_8).length);
        assertThat(newest.deviceLabel()).isEqualTo("iOS");
        assertThat(newest.labelKeyVersion()).isEqualTo(1);
        assertThat(newest.labelNonce()).hasSize(12);
        assertThat(newest.labelCiphertext()).isNotEmpty();
        assertThat(rows.get(1).labelKeyVersion()).isNull();
        assertThat(rows.get(1).labelCiphertext()).isNull();
        assertThat(service.list(subject).backups())
            .extracting(ScheduleBackupSummary::backupId, ScheduleBackupSummary::label)
            .containsExactly(tuple(labeled, "교토"), tuple(first, null));
    }

    // 여러 개 삭제: 삭제 쿼리 자체에 user_id 조건이 있어 다른 사용자의 id를 섞어 보내도 그 기록은 남는다.
    @Test
    void 여러_개_삭제는_내_기록만_지우고_다른_사용자의_기록은_남긴다() {
        String owner = newUser();
        String other = newUser();
        service.giveConsent(owner, 1);
        service.giveConsent(other, 1);
        UUID mineA = create(owner).response().backup().backupId();
        UUID mineB = create(owner).response().backup().backupId();
        UUID mineKept = create(owner).response().backup().backupId();
        UUID othersId = create(other).response().backup().backupId();

        List<UUID> deleted = service.deleteMany(owner, List.of(othersId, mineB, UUID.randomUUID(), mineA));

        assertThat(deleted).containsExactly(mineB, mineA);
        assertThat(service.list(owner).backups()).extracting(ScheduleBackupSummary::backupId)
            .containsExactly(mineKept);
        assertThat(service.list(other).backups()).extracting(ScheduleBackupSummary::backupId)
            .containsExactly(othersId);

        // 서비스를 거치지 않고 삭제 쿼리에 남의 id만 넣어도 지워지지 않는다.
        assertThat(backupRepository.deleteByUserIdAndPublicIdIn(Long.valueOf(owner), List.of(othersId))).isZero();
        assertThat(backupRepository.findByUserIdAndPublicId(Long.valueOf(other), othersId)).isPresent();
    }
}
