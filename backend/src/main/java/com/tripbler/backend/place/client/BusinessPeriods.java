package com.tripbler.backend.place.client;

import java.time.DateTimeException;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Optional;

import com.tripbler.backend.place.dto.GoogleNearbySearchResponse.OpeningHours;

// Google currentOpeningHours.periods를 장소 현지 시간의 영업 구간으로 읽는다.
// 시각 순으로 정렬하고, 종료와 다음 시작이 같은 구간은 하나로 합친다.
record BusinessPeriods(
    List<Period> periods,
    // 종료가 없는 구간 하나뿐인 경우(24시간 영업 표기). 이때 periods는 비어 있다.
    boolean neverCloses
) {

    // 조회 범위는 오늘부터 7일이다. 잘린 마지막 시각은 23:59로 온다.
    private static final int WINDOW_DAYS = 7;
    private static final LocalTime WINDOW_END = LocalTime.of(23, 59);

    // joints: 합치기 전 구간들의 경계. Google의 다음 종료 시각이 합친 구간의 중간을
    // 가리켜도 모순이 아님을 확인하는 데 쓴다.
    record Period(
        LocalDateTime start,
        boolean startTruncated,
        LocalDateTime end,
        boolean endTruncated,
        List<LocalDateTime> joints
    ) {

        boolean contains(LocalDateTime time) {
            return !time.isBefore(start) && time.isBefore(end);
        }

        // 같은 날의 영업인지. 잘린 시작은 실제 시작한 날을 모르므로 묶지 않는다.
        boolean startsSameDayAs(Period other) {
            return !startTruncated
                && !other.startTruncated
                && start.toLocalDate().equals(other.start.toLocalDate());
        }

        private Period join(Period next) {
            List<LocalDateTime> allJoints = new ArrayList<>(joints);
            allJoints.add(end);
            allJoints.addAll(next.joints);

            return new Period(
                start, startTruncated, next.end, next.endTruncated, List.copyOf(allJoints)
            );
        }
    }

    // 구간이 없거나, 읽을 수 없거나, 서로 겹치면 빈 값이다. 일부만 골라 쓰지 않는다.
    static Optional<BusinessPeriods> parse(
        List<OpeningHours.Period> source,
        ZoneId zone,
        LocalDateTime now
    ) {
        if (source == null || source.isEmpty()) {
            return Optional.empty();
        }

        if (source.size() == 1 && isOpenEnded(source.get(0), zone, now)) {
            return Optional.of(new BusinessPeriods(List.of(), true));
        }

        List<Period> parsed = new ArrayList<>();

        for (OpeningHours.Period period : source) {
            LocalDateTime start = period == null ? null : toLocal(period.open(), zone);
            LocalDateTime end = period == null ? null : toLocal(period.close(), zone);

            if (start == null || end == null || !start.isBefore(end)) {
                return Optional.empty();
            }

            parsed.add(new Period(
                start, isTruncated(period.open()), end, isTruncated(period.close()), List.of()
            ));
        }

        parsed.sort(Comparator.comparing(Period::start));

        List<Period> merged = new ArrayList<>();

        for (Period period : parsed) {
            Period last = merged.isEmpty() ? null : merged.get(merged.size() - 1);

            if (last == null || last.end().isBefore(period.start())) {
                merged.add(period);
            } else if (last.end().equals(period.start())) {
                merged.set(merged.size() - 1, last.join(period));
            } else {
                return Optional.empty();
            }
        }

        return Optional.of(new BusinessPeriods(List.copyOf(merged), false));
    }

    Period containing(LocalDateTime time) {
        return periods.stream()
            .filter(period -> period.contains(time))
            .findFirst()
            .orElse(null);
    }

    Period firstAfter(LocalDateTime time) {
        return periods.stream()
            .filter(period -> period.start().isAfter(time))
            .findFirst()
            .orElse(null);
    }

    Period lastEndedBy(LocalDateTime time) {
        return periods.stream()
            .filter(period -> !period.end().isAfter(time))
            .reduce((first, second) -> second)
            .orElse(null);
    }

    // 같은 날 시작하는 영업 구간 중 마지막. 묶을 구간이 없으면 자신이다.
    Period lastOfSameDay(Period period) {
        return periods.stream()
            .filter(period::startsSameDayAs)
            .reduce((first, second) -> second)
            .orElse(period);
    }

    // 조회 범위 7일을 빈틈없이 덮는지.
    boolean coversWholeWindow(LocalDate today) {
        if (neverCloses) {
            return true;
        }

        return periods.size() == 1
            && !periods.get(0).start().isAfter(today.atStartOfDay())
            && !periods.get(0).end().isBefore(
                today.plusDays(WINDOW_DAYS - 1).atTime(WINDOW_END)
            );
    }

    // 24시간 영업 표기(종료 없음)는 시작 날짜 없이 요일과 0시만 올 수 있다.
    private static boolean isOpenEnded(
        OpeningHours.Period period,
        ZoneId zone,
        LocalDateTime now
    ) {
        if (period == null || period.open() == null || period.close() != null) {
            return false;
        }

        if (period.open().date() == null) {
            return Integer.valueOf(0).equals(period.open().hour())
                && Integer.valueOf(0).equals(period.open().minute());
        }

        LocalDateTime start = toLocal(period.open(), zone);
        return start != null && !start.isAfter(now);
    }

    private static boolean isTruncated(OpeningHours.Point point) {
        return Boolean.TRUE.equals(point.truncated());
    }

    // 값이 하나라도 빠졌거나 없는 날짜·시각이면 null이다. 빠진 값을 0으로 보지 않는다.
    private static LocalDateTime toLocal(
        OpeningHours.Point point,
        ZoneId zone
    ) {
        if (point == null || point.date() == null
            || point.hour() == null || point.minute() == null) {
            return null;
        }

        OpeningHours.Date date = point.date();

        if (date.year() == null || date.month() == null || date.day() == null) {
            return null;
        }

        try {
            // 서머타임 시작으로 없는 시각은 실제로 존재하는 시각으로 옮긴다.
            return LocalDateTime
                .of(date.year(), date.month(), date.day(), point.hour(), point.minute())
                .atZone(zone)
                .toLocalDateTime();
        } catch (DateTimeException exception) {
            return null;
        }
    }
}
