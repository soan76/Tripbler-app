package com.tripbler.backend.place.client;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import java.util.stream.Stream;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.MethodSource;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.RetrySuppressedException;

// 엔진 불러오기·실패 처리를 대역으로 확인한다. 실제 경계 데이터는 TimeshapeTimeZoneDataTest가 확인한다.
class TimeshapeTimeZoneClientTest {

    private final AtomicReference<Instant> now =
        new AtomicReference<>(Instant.parse("2026-12-03T00:00:00Z"));

    private final Clock clock = new Clock() {
        @Override
        public ZoneId getZone() {
            return ZoneOffset.UTC;
        }

        @Override
        public Clock withZone(ZoneId zone) {
            return this;
        }

        @Override
        public Instant instant() {
            return now.get();
        }
    };

    @Test
    void 처음_요청에서_한_번만_불러오고_이름순으로_중복_없이_돌려준다() {
        AtomicInteger loads = new AtomicInteger();
        TimeshapeTimeZoneClient client = new TimeshapeTimeZoneClient(
            () -> {
                loads.incrementAndGet();
                return (lat, lng) -> List.of(
                    ZoneId.of("Asia/Urumqi"),
                    ZoneId.of("Asia/Shanghai"),
                    ZoneId.of("Asia/Urumqi")
                );
            },
            clock
        );

        assertEquals(List.of("Asia/Shanghai", "Asia/Urumqi"), client.findTimeZoneIds(1, 2));
        client.findTimeZoneIds(3, 4);
        assertEquals(1, loads.get());
    }

    @Test
    void 불러오기에_실패하면_502이고_1분_동안은_다시_불러오지_않는다() {
        AtomicInteger loads = new AtomicInteger();
        TimeshapeTimeZoneClient client = new TimeshapeTimeZoneClient(
            () -> {
                if (loads.incrementAndGet() == 1) {
                    throw new IllegalStateException("resource missing");
                }
                return (lat, lng) -> List.of(ZoneId.of("Europe/Paris"));
            },
            clock
        );

        assertUnavailable(client);
        now.set(now.get().plusSeconds(59));
        assertUnavailable(client);
        assertEquals(1, loads.get());

        now.set(now.get().plusSeconds(1));
        assertEquals(List.of("Europe/Paris"), client.findTimeZoneIds(1, 2));
        assertEquals(2, loads.get());
    }

    // 불러오기 중 Java Error(힙 부족, 네이티브 라이브러리 로드 실패, 의존성 충돌)도 502이고 1분 동안 다시 불러오지 않는다.
    @ParameterizedTest
    @MethodSource("loadErrors")
    void 불러오기_중_Error도_502이고_1분_동안은_다시_불러오지_않는다(Error error) {
        AtomicInteger loads = new AtomicInteger();
        TimeshapeTimeZoneClient client = new TimeshapeTimeZoneClient(
            () -> {
                if (loads.incrementAndGet() == 1) {
                    throw error;
                }
                return (lat, lng) -> List.of(ZoneId.of("Europe/Paris"));
            },
            clock
        );

        assertUnavailable(client);
        now.set(now.get().plusSeconds(59));
        assertUnavailable(client);
        assertEquals(1, loads.get());

        now.set(now.get().plusSeconds(1));
        assertEquals(List.of("Europe/Paris"), client.findTimeZoneIds(1, 2));
        assertEquals(2, loads.get());
    }

    static Stream<Error> loadErrors() {
        // OutOfMemoryError는 마지막에 둔다. 잡지 못하면 JUnit이 복구 불가 오류로 보고 실행을 멈추므로,
        // 회귀가 생겨도 앞의 경우들이 먼저 실패로 보고되게 한다.
        return Stream.of(
            new UnsatisfiedLinkError("no zstd-jni in java.library.path"),
            new ExceptionInInitializerError("static init failed"),
            new NoSuchMethodError("missing method"),
            new OutOfMemoryError("Java heap space")
        );
    }

    @Test
    void 억제_시간은_불러오기가_실패한_시각부터_센다() {
        AtomicInteger loads = new AtomicInteger();
        TimeshapeTimeZoneClient client = new TimeshapeTimeZoneClient(
            () -> {
                if (loads.incrementAndGet() == 1) {
                    // 불러오기에 10초가 걸린 뒤 실패한 경우.
                    now.set(now.get().plusSeconds(10));
                    throw new IllegalStateException("resource missing");
                }
                return (lat, lng) -> List.of(ZoneId.of("Europe/Paris"));
            },
            clock
        );

        assertUnavailable(client);

        // 실패 시각 기준 59초 뒤(시작 기준 69초 뒤)에도 아직 억제한다.
        now.set(now.get().plusSeconds(59));
        assertUnavailable(client);
        assertEquals(1, loads.get());

        now.set(now.get().plusSeconds(1));
        assertEquals(List.of("Europe/Paris"), client.findTimeZoneIds(1, 2));
        assertEquals(2, loads.get());
    }

    @Test
    void 잡지_않는_Error로_실패해도_1분_동안은_다시_불러오지_않는다() {
        AtomicInteger loads = new AtomicInteger();
        TimeshapeTimeZoneClient client = new TimeshapeTimeZoneClient(
            () -> {
                if (loads.incrementAndGet() == 1) {
                    throw new StackOverflowError();
                }
                return (lat, lng) -> List.of(ZoneId.of("Europe/Paris"));
            },
            clock
        );

        // 처리 대상이 아닌 Error는 그대로 올라간다(전역 처리기가 500으로 답한다).
        assertThrows(StackOverflowError.class, () -> client.findTimeZoneIds(1, 2));

        now.set(now.get().plusSeconds(59));
        assertThrows(RetrySuppressedException.class, () -> client.findTimeZoneIds(1, 2));
        assertEquals(1, loads.get());

        now.set(now.get().plusSeconds(1));
        assertEquals(List.of("Europe/Paris"), client.findTimeZoneIds(1, 2));
        assertEquals(2, loads.get());
    }

    @Test
    void 실패한_순간만_일반_502이고_멈춘_동안은_재시도_억제_오류다() {
        TimeshapeTimeZoneClient client = new TimeshapeTimeZoneClient(
            () -> {
                throw new IllegalStateException("resource missing");
            },
            clock
        );

        // 실제 실패: 원인이 붙은 일반 BusinessException(전역 처리기가 ERROR로 남긴다).
        BusinessException failure = assertThrows(BusinessException.class, () -> client.findTimeZoneIds(1, 2));
        assertFalse(failure instanceof RetrySuppressedException);
        assertInstanceOf(IllegalStateException.class, failure.getCause());

        // 멈춘 동안: 같은 502 코드지만 DEBUG로만 남는 재시도 억제 오류.
        RetrySuppressedException suppressed =
            assertThrows(RetrySuppressedException.class, () -> client.findTimeZoneIds(1, 2));
        assertEquals(ErrorCode.TIME_ZONE_UNAVAILABLE, suppressed.getErrorCode());
    }

    @Test
    void 조회_중_Error도_502() {
        TimeshapeTimeZoneClient client = new TimeshapeTimeZoneClient(
            () -> (lat, lng) -> {
                throw new NoClassDefFoundError("com/esri/core/geometry/Point");
            },
            clock
        );

        assertUnavailable(client);
    }

    @Test
    void 조회_중_예외는_502() {
        TimeshapeTimeZoneClient client = new TimeshapeTimeZoneClient(
            () -> (lat, lng) -> {
                throw new IllegalStateException("broken index");
            },
            clock
        );

        assertUnavailable(client);
    }

    private static void assertUnavailable(TimeshapeTimeZoneClient client) {
        BusinessException exception = assertThrows(
            BusinessException.class,
            () -> client.findTimeZoneIds(1, 2)
        );
        assertEquals(ErrorCode.TIME_ZONE_UNAVAILABLE, exception.getErrorCode());
    }
}
