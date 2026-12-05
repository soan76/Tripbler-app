package com.tripbler.backend.schedule.service;

import java.time.Clock;
import java.time.Instant;
import java.util.HashSet;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.common.ratelimit.RateLimitBucket;
import com.tripbler.backend.schedule.dto.ScheduleBackupConsentResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupCreateRequest;
import com.tripbler.backend.schedule.dto.ScheduleBackupCreateResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupDetailResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupListResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupSummary;
import com.tripbler.backend.schedule.entity.ScheduleBackup;
import com.tripbler.backend.schedule.entity.ScheduleBackupConsent;
import com.tripbler.backend.schedule.repository.ScheduleBackupConsentRepository;
import com.tripbler.backend.schedule.repository.ScheduleBackupListRow;
import com.tripbler.backend.schedule.repository.ScheduleBackupRepository;
import com.tripbler.backend.user.entity.User;
import com.tripbler.backend.user.repository.UserRepository;

// 일정 서버 백업: 동의, 목록, 만들기(최대 50개), 내려받기, 삭제·여러 개 삭제(docs/schedule-backup-api.md).
// 사용자는 JWT sub로만 정하고, 모든 조회·삭제에 사용자 id 조건을 건다. 원문·기록 이름은 로그에 남기지 않는다.
@Service
public class ScheduleBackupService {

    private static final Logger log = LoggerFactory.getLogger(ScheduleBackupService.class);

    private static final List<RateLimitBucket> CREATE_LIMITS = List.of(
        RateLimitBucket.SCHEDULE_BACKUP_CREATE_USER_MINUTE,
        RateLimitBucket.SCHEDULE_BACKUP_CREATE_USER_DAY
    );
    private static final List<RateLimitBucket> READ_LIMITS = List.of(
        RateLimitBucket.SCHEDULE_BACKUP_READ_USER_MINUTE
    );
    private static final List<RateLimitBucket> WRITE_LIMITS = List.of(
        RateLimitBucket.SCHEDULE_BACKUP_WRITE_USER_MINUTE
    );

    private final ScheduleBackupRepository backupRepository;
    private final ScheduleBackupConsentRepository consentRepository;
    private final UserRepository userRepository;
    private final ScheduleBackupCipher cipher;
    private final SchedulePayloadInspector inspector;
    private final AuthRateLimiter rateLimiter;
    private final Clock clock;

    @Autowired
    public ScheduleBackupService(
        ScheduleBackupRepository backupRepository,
        ScheduleBackupConsentRepository consentRepository,
        UserRepository userRepository,
        ScheduleBackupCipher cipher,
        SchedulePayloadInspector inspector,
        AuthRateLimiter rateLimiter
    ) {
        this(backupRepository, consentRepository, userRepository, cipher, inspector, rateLimiter,
            Clock.systemUTC());
    }

    ScheduleBackupService(
        ScheduleBackupRepository backupRepository,
        ScheduleBackupConsentRepository consentRepository,
        UserRepository userRepository,
        ScheduleBackupCipher cipher,
        SchedulePayloadInspector inspector,
        AuthRateLimiter rateLimiter,
        Clock clock
    ) {
        this.backupRepository = backupRepository;
        this.consentRepository = consentRepository;
        this.userRepository = userRepository;
        this.cipher = cipher;
        this.inspector = inspector;
        this.rateLimiter = rateLimiter;
        this.clock = clock;
    }

    @Transactional(readOnly = true)
    public ScheduleBackupConsentResponse getConsent(String subject) {
        rateLimiter.acquireAll(subject, READ_LIMITS);
        return consentRepository.findById(userId(subject))
            .filter(ScheduleBackupService::isCurrent)
            .map(c -> new ScheduleBackupConsentResponse(true, c.getConsentVersion(), c.getConsentedAt()))
            .orElseGet(ScheduleBackupConsentResponse::none);
    }

    // 지금 문구 버전만 받는다. 이미 같은 버전으로 동의했으면 기록을 바꾸지 않는다.
    @Transactional
    public ScheduleBackupConsentResponse giveConsent(String subject, int consentVersion) {
        rateLimiter.acquireAll(subject, WRITE_LIMITS);
        if (consentVersion != ScheduleBackupPolicy.CURRENT_CONSENT_VERSION) {
            throw new BusinessException(ErrorCode.INVALID_CONSENT_VERSION);
        }

        Long userId = userId(subject);
        Instant now = clock.instant();
        ScheduleBackupConsent consent = consentRepository.findForUpdate(userId)
            .map(existing -> {
                if (!isCurrent(existing)) {
                    existing.renew(consentVersion, now);
                }
                return existing;
            })
            .orElseGet(() -> consentRepository.save(
                new ScheduleBackupConsent(findUser(userId), consentVersion, now)
            ));

        return new ScheduleBackupConsentResponse(true, consent.getConsentVersion(), consent.getConsentedAt());
    }

    // 동의 철회: 그 계정의 서버 백업을 모두 지우고 동의 기록도 지운다.
    @Transactional
    public void withdrawConsent(String subject) {
        rateLimiter.acquireAll(subject, WRITE_LIMITS);
        Long userId = userId(subject);
        consentRepository.findForUpdate(userId);
        backupRepository.deleteAllByUserId(userId);
        consentRepository.deleteAllByUserId(userId);
    }

    // 동의하지 않았어도 목록은 답한다(철회 뒤 빈 목록 확인용). 새 것부터.
    // 원문 암호문은 읽지 않고 목록에 필요한 열만 읽는다(ScheduleBackupListRow).
    // 기록 이름은 항목마다 복호화하고, 풀지 못한 항목만 이름을 null로 둔다(키 설정이 없어도 목록은 답함).
    @Transactional(readOnly = true)
    public ScheduleBackupListResponse list(String subject) {
        rateLimiter.acquireAll(subject, READ_LIMITS);
        Long userId = userId(subject);
        List<ScheduleBackupSummary> backups = backupRepository
            .findListRowsByUserId(userId)
            .stream()
            .map(row -> summary(row, userId))
            .toList();
        return new ScheduleBackupListResponse(
            ScheduleBackupPolicy.MAX_BACKUPS,
            ScheduleBackupPolicy.MAX_PAYLOAD_BYTES,
            backups
        );
    }

    // 본문을 읽기 전에 부른다(한도를 넘은 요청은 본문을 해석하지 않는다).
    public void acquireCreateLimit(String subject) {
        rateLimiter.acquireAll(subject, CREATE_LIMITS);
    }

    // 같은 계정의 만들기는 동의 행 잠금으로 줄 세워, 두 기기에서 동시에 만들어도 50개를 넘지 않는다.
    @Transactional
    public CreateResult create(String subject, ScheduleBackupCreateRequest request) {
        Long userId = userId(subject);
        if (!cipher.isAvailable()) {
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_UNAVAILABLE);
        }

        consentRepository.findForUpdate(userId)
            .filter(ScheduleBackupService::isCurrent)
            .orElseThrow(() -> new BusinessException(ErrorCode.SCHEDULE_BACKUP_CONSENT_REQUIRED));

        Optional<ScheduleBackup> duplicate =
            backupRepository.findByUserIdAndRequestId(userId, request.requestId());
        if (duplicate.isPresent()) {
            // 처음 저장한 그대로(이름 포함) 돌려준다. 이번 요청의 이름은 쓰지 않는다.
            return new CreateResult(
                new ScheduleBackupCreateResponse(summary(duplicate.get(), userId), null),
                false
            );
        }

        // 가득 차면 원문을 검사·암호화하기 전에 거절한다.
        if (backupRepository.countByUserId(userId) >= ScheduleBackupPolicy.MAX_BACKUPS) {
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_LIMIT_REACHED);
        }

        SchedulePayloadInspector.Result inspected =
            inspector.inspect(request.payload(), request.schemaVersion());

        UUID publicId = UUID.randomUUID();
        ScheduleBackupCipher.Encrypted encrypted = cipher.encrypt(request.payload(), userId, publicId);

        ScheduleBackup backup = new ScheduleBackup(
            publicId,
            userRepository.getReferenceById(userId),
            request.requestId(),
            clock.instant(),
            request.schemaVersion(),
            inspected.itemCount(),
            inspected.archivedCount(),
            inspected.sizeBytes(),
            request.deviceLabel(),
            encrypted.keyVersion(),
            encrypted.nonce(),
            encrypted.ciphertext()
        );
        if (request.label() != null) {
            ScheduleBackupCipher.Encrypted label = cipher.encryptLabel(request.label(), userId, publicId);
            backup.attachLabel(label.keyVersion(), label.nonce(), label.ciphertext());
        }
        ScheduleBackup saved = backupRepository.save(backup);

        return new CreateResult(
            new ScheduleBackupCreateResponse(ScheduleBackupSummary.from(saved, request.label()), null),
            true
        );
    }

    // 남의 것·없는 것·형식이 틀린 id는 모두 404로 같게 답한다.
    @Transactional(readOnly = true)
    public ScheduleBackupDetailResponse get(String subject, String backupId) {
        rateLimiter.acquireAll(subject, READ_LIMITS);
        Long userId = userId(subject);
        ScheduleBackup backup = find(userId, backupId);
        String payload = cipher.decrypt(
            new ScheduleBackupCipher.Encrypted(backup.getKeyVersion(), backup.getNonce(), backup.getCiphertext()),
            userId,
            backup.getPublicId()
        );
        return new ScheduleBackupDetailResponse(summary(backup, userId), payload);
    }

    private ScheduleBackupSummary summary(ScheduleBackup backup, Long userId) {
        return ScheduleBackupSummary.from(backup, label(
            backup.getLabelKeyVersion(), backup.getLabelNonce(), backup.getLabelCiphertext(),
            userId, backup.getPublicId()));
    }

    private ScheduleBackupSummary summary(ScheduleBackupListRow row, Long userId) {
        return new ScheduleBackupSummary(
            row.publicId(),
            row.createdAt(),
            row.schemaVersion(),
            row.itemCount(),
            row.archivedCount(),
            row.sizeBytes(),
            row.deviceLabel(),
            label(row.labelKeyVersion(), row.labelNonce(), row.labelCiphertext(), userId, row.publicId())
        );
    }

    // 이름이 없으면(예전 행 포함) null. 복호화 실패도 null이다(ScheduleBackupCipher.decryptLabel).
    private String label(Integer keyVersion, byte[] nonce, byte[] ciphertext, Long userId, UUID publicId) {
        if (keyVersion == null || nonce == null || ciphertext == null) {
            return null;
        }
        return cipher.decryptLabel(
            new ScheduleBackupCipher.Encrypted(keyVersion, nonce, ciphertext), userId, publicId);
    }

    // 만들기의 개수 확인과 어긋나지 않게, 만들기처럼 동의 행 잠금으로 줄 세운다.
    // 동의 행이 없어도(철회하면 백업도 모두 지워져 지울 것이 없다) 그대로 진행해 404로 답한다.
    // 엔티티를 읽지 않고 사용자 조건을 건 쿼리로 지운다. 지운 행이 없으면 404.
    @Transactional
    public void delete(String subject, String backupId) {
        rateLimiter.acquireAll(subject, WRITE_LIMITS);
        Long userId = userId(subject);
        UUID publicId = parsePublicId(backupId);
        consentRepository.findForUpdate(userId);
        if (backupRepository.deleteByUserIdAndPublicId(userId, publicId) == 0) {
            throw notFound();
        }
    }

    // 여러 개 삭제(본문 검증은 ScheduleBackupRequestReader). 고른 개수와 상관없이 "삭제·동의 변경" 한도를 1회 쓴다.
    // 하나 삭제처럼 동의 행 잠금으로 줄 세우고, 동의가 없어도 진행한다. 암호문을 읽지 않도록 내 기록 중 고른 id만
    // 조회한 뒤 사용자 조건을 건 쿼리로 지운다. 없는 id·다른 사용자 id는 조용히 건너뛴다(존재 여부를 알리지 않음).
    // 지운 id를 요청 순서대로 돌려준다. 로그에는 사용자 id와 개수만 남긴다.
    @Transactional
    public List<UUID> deleteMany(String subject, List<UUID> backupIds) {
        rateLimiter.acquireAll(subject, WRITE_LIMITS);
        Long userId = userId(subject);
        consentRepository.findForUpdate(userId);
        Set<UUID> owned = new HashSet<>(backupRepository.findPublicIdsByUserIdAndPublicIdIn(userId, backupIds));
        if (!owned.isEmpty()) {
            backupRepository.deleteByUserIdAndPublicIdIn(userId, owned);
        }
        log.info("일정 서버 기록 여러 개 삭제: userId={}, requested={}, deleted={}",
            userId, backupIds.size(), owned.size());
        return backupIds.stream().filter(owned::contains).toList();
    }

    private ScheduleBackup find(Long userId, String backupId) {
        return backupRepository.findByUserIdAndPublicId(userId, parsePublicId(backupId))
            .orElseThrow(ScheduleBackupService::notFound);
    }

    private static UUID parsePublicId(String backupId) {
        try {
            return UUID.fromString(backupId);
        } catch (IllegalArgumentException exception) {
            throw notFound();
        }
    }

    private User findUser(Long userId) {
        return userRepository.findById(userId)
            .orElseThrow(() -> new BusinessException(ErrorCode.USER_NOT_FOUND));
    }

    private static boolean isCurrent(ScheduleBackupConsent consent) {
        return consent.getConsentVersion() >= ScheduleBackupPolicy.CURRENT_CONSENT_VERSION;
    }

    private static BusinessException notFound() {
        return new BusinessException(ErrorCode.SCHEDULE_BACKUP_NOT_FOUND);
    }

    // 이 서버가 발급한 토큰의 sub는 사용자 id(숫자)다. 숫자가 아니면 400으로 막는다.
    private static Long userId(String subject) {
        try {
            return Long.valueOf(subject);
        } catch (NumberFormatException exception) {
            throw new BusinessException(ErrorCode.INVALID_REQUEST);
        }
    }

    public record CreateResult(ScheduleBackupCreateResponse response, boolean created) {
    }
}
