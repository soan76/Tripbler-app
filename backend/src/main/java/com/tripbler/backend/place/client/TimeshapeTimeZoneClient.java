package com.tripbler.backend.place.client;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.util.List;
import java.util.function.Supplier;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.RetrySuppressedException;

import net.iakovlev.timeshape.TimeZoneEngine;

// Timeshape(timezone-boundary-builder 경계 데이터, ODbL)로 서버 안에서 좌표의 시간대를 찾는다. 외부 호출은 없다.
// 경계 데이터는 처음 요청할 때 한 번 불러온다(약 2초, 힙 약 220MB 실측. docs/places-timezone-api.md).
// 서버를 켤 때 불러오지 않는 이유: 시간대를 쓰지 않는 테스트·실행에서 메모리와 시작 시간을 아끼려고.
// 불러온 엔진은 읽기만 하므로 여러 요청이 함께 조회해도 된다.
@Component
public class TimeshapeTimeZoneClient implements TimeZoneClient {

    // 불러오기에 실패하면 이 시간 동안은 다시 시도하지 않고 바로 실패한다(요청마다 2초씩 다시 읽지 않게).
    // 실패에는 Java Error도 넣는다: 힙 부족(OutOfMemoryError), zstd-jni 네이티브 로드 실패(UnsatisfiedLinkError),
    // 의존성 버전 충돌(NoSuchMethodError) 등 LinkageError. 이때도 500이 아니라 502로 답한다.
    static final Duration LOAD_RETRY_DELAY = Duration.ofMinutes(1);

    private static final Logger log =
        LoggerFactory.getLogger(TimeshapeTimeZoneClient.class);

    // 좌표 → 시간대 목록. 테스트에서 엔진 대신 대역을 넣는다.
    @FunctionalInterface
    interface Lookup {
        List<ZoneId> queryAll(double latitude, double longitude);
    }

    private final Supplier<Lookup> loader;
    private final Clock clock;

    private volatile Lookup lookup;

    // load()의 synchronized 안에서만 읽고 쓴다.
    private Instant lastLoadFailureAt;

    @Autowired
    public TimeshapeTimeZoneClient() {
        this(
            () -> {
                TimeZoneEngine engine = TimeZoneEngine.initialize();
                return engine::queryAll;
            },
            Clock.systemUTC()
        );
    }

    TimeshapeTimeZoneClient(
        Supplier<Lookup> loader,
        Clock clock
    ) {
        this.loader = loader;
        this.clock = clock;
    }

    @Override
    public List<String> findTimeZoneIds(double latitude, double longitude) {
        Lookup current = lookup;
        if (current == null) {
            current = load();
        }

        List<ZoneId> zones;
        try {
            zones = current.queryAll(latitude, longitude);
        } catch (RuntimeException | LinkageError | OutOfMemoryError exception) {
            throw unavailable(exception);
        }

        return zones.stream()
            .map(ZoneId::getId)
            .distinct()
            .sorted()
            .toList();
    }

    // 처음 요청들이 함께 와도 한 번만 불러온다. 나머지 요청은 끝날 때까지 기다린다.
    private synchronized Lookup load() {
        if (lookup != null) {
            return lookup;
        }

        Instant now = clock.instant();
        if (
            lastLoadFailureAt != null
                && now.isBefore(lastLoadFailureAt.plus(LOAD_RETRY_DELAY))
        ) {
            // 원래 실패는 그때 ERROR로 남았으므로 이 응답은 DEBUG로만 남는다(RetrySuppressedException).
            throw new RetrySuppressedException(ErrorCode.TIME_ZONE_UNAVAILABLE);
        }

        long startedAt = System.nanoTime();
        boolean loadedOk = false;
        try {
            Lookup loaded = loader.get();
            lookup = loaded;
            loadedOk = true;
            log.info(
                "시간대 경계 데이터 불러옴: {}ms",
                Duration.ofNanos(System.nanoTime() - startedAt).toMillis()
            );
            return loaded;
        } catch (RuntimeException | LinkageError | OutOfMemoryError exception) {
            throw unavailable(exception);
        } finally {
            // 잡지 않는 Error(StackOverflowError 등)로 끝나도 억제 시각을 남겨 요청마다 다시 불러오지 않게 한다.
            // 불러오기는 약 2초 걸리므로 시작 시각이 아니라 실패한 시각부터 센다.
            if (!loadedOk) {
                lastLoadFailureAt = clock.instant();
            }
        }
    }

    // 좌표는 위치 정보라 예외 메시지에 넣지 않는다.
    private static BusinessException unavailable(Throwable cause) {
        return new BusinessException(
            ErrorCode.TIME_ZONE_UNAVAILABLE,
            ErrorCode.TIME_ZONE_UNAVAILABLE.getMessage(),
            cause
        );
    }
}
