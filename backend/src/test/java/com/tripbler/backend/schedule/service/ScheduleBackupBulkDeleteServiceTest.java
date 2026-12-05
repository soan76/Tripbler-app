package com.tripbler.backend.schedule.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyCollection;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import java.util.stream.IntStream;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.mockito.InOrder;

import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.common.ratelimit.RateLimitBucket;
import com.tripbler.backend.schedule.repository.ScheduleBackupConsentRepository;
import com.tripbler.backend.schedule.repository.ScheduleBackupRepository;
import com.tripbler.backend.user.repository.UserRepository;

import tools.jackson.databind.json.JsonMapper;

// 여러 개 삭제: 한도 1회, 동의 행 잠금 먼저, 사용자 조건으로 고른 id만 지우고 그 id를 요청 순서대로 돌려준다.
// 저장소는 대역이라 "내 기록"은 사용자 조건 조회가 돌려주는 id로 흉내 낸다(실제 사용자 조건은 ScheduleBackupPersistenceTest).
class ScheduleBackupBulkDeleteServiceTest {

    private static final String SUBJECT = "7";
    private static final long USER_ID = 7L;

    private ScheduleBackupRepository backupRepository;
    private ScheduleBackupConsentRepository consentRepository;
    private AuthRateLimiter rateLimiter;
    private ScheduleBackupService service;

    @BeforeEach
    void setUp() {
        backupRepository = mock(ScheduleBackupRepository.class);
        consentRepository = mock(ScheduleBackupConsentRepository.class);
        rateLimiter = mock(AuthRateLimiter.class);
        service = new ScheduleBackupService(
            backupRepository, consentRepository, mock(UserRepository.class),
            mock(ScheduleBackupCipher.class), new SchedulePayloadInspector(new JsonMapper()), rateLimiter,
            Clock.fixed(Instant.parse("2026-12-05T10:00:00Z"), ZoneOffset.UTC)
        );
        when(consentRepository.findForUpdate(USER_ID)).thenReturn(Optional.empty());
    }

    // 이 사용자의 기록이 mine일 때, 사용자 조건 조회는 요청 id 중 mine에 있는 것만 돌려준다.
    private void ownedBackups(List<UUID> mine) {
        when(backupRepository.findPublicIdsByUserIdAndPublicIdIn(eq(USER_ID), anyCollection()))
            .thenAnswer(invocation -> {
                Collection<UUID> requested = invocation.getArgument(1);
                return mine.stream().filter(requested::contains).toList();
            });
    }

    @SuppressWarnings("unchecked")
    private Collection<UUID> deletedArgument() {
        ArgumentCaptor<Collection<UUID>> captor = ArgumentCaptor.forClass(Collection.class);
        verify(backupRepository).deleteByUserIdAndPublicIdIn(eq(USER_ID), captor.capture());
        return captor.getValue();
    }

    @Test
    void 내_기록_3개_중_2개를_지우고_지운_id를_요청_순서대로_돌려준다() {
        UUID a = UUID.randomUUID();
        UUID b = UUID.randomUUID();
        UUID c = UUID.randomUUID();
        ownedBackups(List.of(a, b, c));

        List<UUID> deleted = service.deleteMany(SUBJECT, List.of(c, a));

        assertThat(deleted).containsExactly(c, a);
        assertThat(deletedArgument()).containsExactlyInAnyOrder(a, c);
    }

    @Test
    void 없는_id가_섞이면_있는_것만_지운다() {
        UUID mine = UUID.randomUUID();
        UUID missing = UUID.randomUUID();
        ownedBackups(List.of(mine));

        List<UUID> deleted = service.deleteMany(SUBJECT, List.of(missing, mine));

        assertThat(deleted).containsExactly(mine);
        assertThat(deletedArgument()).containsExactly(mine);
    }

    // IDOR: 다른 사용자의 id는 사용자 조건 조회에 나오지 않으므로 지우지 않고 응답에도 넣지 않는다.
    @Test
    void 다른_사용자의_id는_지우지_않고_응답에도_없다() {
        UUID mine = UUID.randomUUID();
        UUID others = UUID.randomUUID();
        ownedBackups(List.of(mine));

        List<UUID> deleted = service.deleteMany(SUBJECT, List.of(others, mine));

        assertThat(deleted).containsExactly(mine).doesNotContain(others);
        assertThat(deletedArgument()).containsExactly(mine).doesNotContain(others);
        verify(backupRepository, never()).deleteByUserIdAndPublicIdIn(eq(8L), anyCollection());
    }

    @Test
    void 지울_것이_없으면_삭제_쿼리_없이_빈_목록() {
        ownedBackups(List.of());

        assertThat(service.deleteMany(SUBJECT, List.of(UUID.randomUUID()))).isEmpty();
        verify(backupRepository, never()).deleteByUserIdAndPublicIdIn(any(), anyCollection());
    }

    @Test
    void 오십개를_골라도_한도는_삭제_묶음에서_한_번만_쓴다() {
        List<UUID> fifty = IntStream.range(0, 50).mapToObj(i -> UUID.randomUUID()).toList();
        ownedBackups(new ArrayList<>(fifty));

        assertThat(service.deleteMany(SUBJECT, fifty)).hasSize(50);

        verify(rateLimiter, times(1)).acquireAll(anyString(), anyList());
        verify(rateLimiter).acquireAll(SUBJECT, List.of(RateLimitBucket.SCHEDULE_BACKUP_WRITE_USER_MINUTE));
    }

    @Test
    void 한도를_먼저_확인하고_동의_행을_잠근_뒤_고르고_지운다() {
        UUID mine = UUID.randomUUID();
        ownedBackups(List.of(mine));

        service.deleteMany(SUBJECT, List.of(mine));

        InOrder order = inOrder(rateLimiter, consentRepository, backupRepository);
        order.verify(rateLimiter).acquireAll(eq(SUBJECT), anyList());
        order.verify(consentRepository).findForUpdate(USER_ID);
        order.verify(backupRepository).findPublicIdsByUserIdAndPublicIdIn(eq(USER_ID), anyCollection());
        order.verify(backupRepository).deleteByUserIdAndPublicIdIn(eq(USER_ID), anyCollection());
        // 암호문이 든 엔티티를 읽지 않는다.
        verify(backupRepository, never()).findByUserIdAndPublicId(any(), any());
        verify(backupRepository, never()).findAll();
    }

    @Test
    void 한도를_넘으면_잠그거나_지우지_않는다() {
        doThrow(new TooManyRequestsException(30)).when(rateLimiter).acquireAll(eq(SUBJECT), anyList());

        assertThatThrownBy(() -> service.deleteMany(SUBJECT, List.of(UUID.randomUUID())))
            .isInstanceOf(TooManyRequestsException.class);
        verify(consentRepository, never()).findForUpdate(any());
        verify(backupRepository, never()).deleteByUserIdAndPublicIdIn(any(), anyCollection());
    }
}
