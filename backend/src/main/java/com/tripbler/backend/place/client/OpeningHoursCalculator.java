package com.tripbler.backend.place.client;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeParseException;
import java.time.temporal.ChronoUnit;
import java.util.Set;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;

import com.tripbler.backend.place.client.BusinessPeriods.Period;
import com.tripbler.backend.place.dto.GoogleNearbySearchResponse.OpeningHours;
import com.tripbler.backend.place.dto.OpeningHoursResponse;
import com.tripbler.backend.place.dto.OpeningHoursResponse.LocalTimePoint;
import com.tripbler.backend.place.dto.OpeningHoursResponse.Status;

// Google 영업시간을 장소 현지 시간 기준의 응답으로 계산한다.
// 규칙은 docs/places-api/opening-hours.md의 "계산 규칙"을 따른다.
// 모르는 값은 추측하지 않고 null로 둔다.
@Component
class OpeningHoursCalculator {

    // "+09:00" 같은 오프셋은 서머타임을 알 수 없으므로 IANA ID만 받는다.
    private static final Set<String> ZONE_IDS = ZoneId.getAvailableZoneIds();

    private final Clock clock;

    @Autowired
    OpeningHoursCalculator() {
        this(Clock.systemUTC());
    }

    OpeningHoursCalculator(Clock clock) {
        this.clock = clock;
    }

    OpeningHoursResponse calculate(
        OpeningHours hours,
        String timeZoneId
    ) {
        ZoneId zone = timeZoneId != null && ZONE_IDS.contains(timeZoneId)
            ? ZoneId.of(timeZoneId)
            : null;
        String zoneId = zone == null ? null : zone.getId();

        // 영업 여부는 openNow만 따른다.
        if (hours == null || hours.openNow() == null) {
            return withoutTimes(Status.UNKNOWN, zoneId);
        }

        boolean open = hours.openNow();

        if (zone == null) {
            return withoutTimes(open ? Status.OPEN : Status.CLOSED, null);
        }

        Moment now = new Moment(clock.instant(), zone);
        LocalDateTime nextClose = futureTime(hours.nextCloseTime(), now);
        LocalDateTime nextOpen = futureTime(hours.nextOpenTime(), now);
        BusinessPeriods periods = BusinessPeriods
            .parse(hours.periods(), zone, now.local())
            .orElse(null);

        return open
            ? whenOpen(now, periods, nextClose, nextOpen)
            : whenClosed(now, periods, nextOpen);
    }

    private OpeningHoursResponse whenOpen(
        Moment now,
        BusinessPeriods periods,
        LocalDateTime nextClose,
        LocalDateTime nextOpen
    ) {
        // 종료가 없다는 구간과 다음 종료 시각이 함께 오면 모순이므로 구간을 쓰지 않는다.
        if (periods != null && periods.neverCloses()) {
            return nextClose == null
                ? open24Hours(now)
                : now.response(Status.OPEN, nextClose, null, null, nextClose);
        }

        Period current = periods == null ? null : periods.containing(now.local());

        if (current == null
            || !matchesClose(current, nextClose)
            || !matchesOpenAfter(periods, current, nextOpen)) {
            return now.response(Status.OPEN, nextClose, null, null, nextClose);
        }

        if (periods.coversWholeWindow(now.today())) {
            return open24Hours(now);
        }

        LocalDateTime close = closeOf(current, nextClose);

        if (close == null) {
            return now.response(Status.OPEN, null, null, null, null);
        }

        // 같은 날 시작하는 다음 구간이 있으면 그 사이가 브레이크 타임이다.
        Period next = periods.firstAfter(now.local());

        if (next == null || !next.startsSameDayAs(current)) {
            return now.response(Status.OPEN, close, null, close, close);
        }

        return now.response(
            Status.OPEN, close, next.start(), lastCloseOf(periods, next), close
        );
    }

    private OpeningHoursResponse whenClosed(
        Moment now,
        BusinessPeriods periods,
        LocalDateTime nextOpen
    ) {
        if (periods != null && nextOpen != null && periods.containing(now.local()) == null) {
            Period previous = periods.lastEndedBy(now.local());
            Period next = periods.firstAfter(now.local());

            if (previous != null && next != null
                && next.start().equals(nextOpen)
                && next.startsSameDayAs(previous)) {
                return now.response(
                    Status.ON_BREAK, null, nextOpen, lastCloseOf(periods, next), nextOpen
                );
            }
        }

        return now.response(Status.CLOSED, null, nextOpen, null, nextOpen);
    }

    private static OpeningHoursResponse open24Hours(Moment now) {
        return new OpeningHoursResponse(
            Status.OPEN_24_HOURS,
            now.zone().getId(),
            null,
            null,
            null,
            now.secondsUntilMidnight()
        );
    }

    private static OpeningHoursResponse withoutTimes(Status status, String zoneId) {
        return new OpeningHoursResponse(status, zoneId, null, null, null, null);
    }

    // 다음 종료 시각이 지금 구간과 맞는지. 범위에서 잘린 구간은 그 뒤에 끝날 수 있다.
    private static boolean matchesClose(Period current, LocalDateTime nextClose) {
        return nextClose == null
            || nextClose.equals(current.end())
            || current.joints().contains(nextClose)
            || (current.endTruncated() && nextClose.isAfter(current.end()));
    }

    private static boolean matchesOpenAfter(
        BusinessPeriods periods,
        Period current,
        LocalDateTime nextOpen
    ) {
        if (nextOpen == null || current.joints().contains(nextOpen)) {
            return true;
        }

        Period next = periods.firstAfter(current.start());
        return next == null
            ? nextOpen.isAfter(current.end())
            : nextOpen.equals(next.start());
    }

    // 지금 구간이 실제로 끝나는 시각. 잘린 끝점은 실제 종료가 아니므로 모르는 값이다.
    private static LocalDateTime closeOf(Period current, LocalDateTime nextClose) {
        if (nextClose == null || !current.endTruncated()) {
            return nextClose == null ? null : current.end();
        }

        return nextClose.isAfter(current.end()) ? nextClose : null;
    }

    private static LocalDateTime lastCloseOf(BusinessPeriods periods, Period period) {
        Period last = periods.lastOfSameDay(period);
        return last.endTruncated() ? null : last.end();
    }

    // 장소 현지 시각. 값이 없거나 읽을 수 없거나 이미 지났으면 null이다.
    private static LocalDateTime futureTime(String timestamp, Moment now) {
        if (timestamp == null) {
            return null;
        }

        try {
            Instant instant = OffsetDateTime.parse(timestamp).toInstant();

            return instant.isAfter(now.instant())
                ? LocalDateTime
                    .ofInstant(instant, now.zone())
                    .truncatedTo(ChronoUnit.MINUTES)
                : null;
        } catch (DateTimeParseException exception) {
            return null;
        }
    }

    // 계산 기준 시각과 장소 시간대.
    private record Moment(Instant instant, ZoneId zone) {

        LocalDateTime local() {
            return LocalDateTime.ofInstant(instant, zone);
        }

        LocalDate today() {
            return local().toLocalDate();
        }

        // changesAt: 영업 상태가 다음에 바뀌는 시각. 모르면 유효 시간도 모른다.
        OpeningHoursResponse response(
            Status status,
            LocalDateTime nextCloseAt,
            LocalDateTime nextOpenAt,
            LocalDateTime lastCloseAt,
            LocalDateTime changesAt
        ) {
            return new OpeningHoursResponse(
                status,
                zone.getId(),
                point(nextCloseAt),
                point(nextOpenAt),
                point(lastCloseAt),
                changesAt == null
                    ? null
                    : Math.min(secondsUntil(changesAt), secondsUntilMidnight())
            );
        }

        // 날짜가 바뀌면 dayOffset이 틀어지므로 현지 자정을 넘겨 쓰지 않는다.
        long secondsUntilMidnight() {
            return secondsUntil(today().plusDays(1).atStartOfDay());
        }

        private long secondsUntil(LocalDateTime time) {
            return Math.max(
                0, Duration.between(instant, time.atZone(zone).toInstant()).toSeconds()
            );
        }

        private LocalTimePoint point(LocalDateTime time) {
            return time == null ? null : LocalTimePoint.of(time, today());
        }
    }
}
