package com.tripbler.backend.place.dto;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.time.temporal.ChronoUnit;

import com.fasterxml.jackson.annotation.JsonProperty;

// 장소 상세의 영업시간. 형식과 계산 규칙은 docs/places-api/opening-hours.md에 있다.
// 필드는 항상 내려가고, 모르는 값은 null이다.
public record OpeningHoursResponse(
    Status status,
    String timeZoneId,
    LocalTimePoint nextCloseAt,
    LocalTimePoint nextOpenAt,
    LocalTimePoint lastCloseAt,
    // 응답 시점부터 이 값을 그대로 써도 되는 시간(초).
    Long validForSeconds
) {

    public enum Status {
        @JsonProperty("open") OPEN,
        @JsonProperty("open_24_hours") OPEN_24_HOURS,
        @JsonProperty("on_break") ON_BREAK,
        @JsonProperty("closed") CLOSED,
        @JsonProperty("unknown") UNKNOWN
    }

    // 장소 현지 시간. dayOffset은 응답할 때의 현지 날짜와의 차이(0=오늘, 1=내일)다.
    public record LocalTimePoint(
        String date,
        String time,
        int dayOffset
    ) {

        private static final DateTimeFormatter TIME =
            DateTimeFormatter.ofPattern("HH:mm");

        public static LocalTimePoint of(
            LocalDateTime dateTime,
            LocalDate today
        ) {
            return new LocalTimePoint(
                dateTime.toLocalDate().toString(),
                dateTime.format(TIME),
                Math.toIntExact(
                    ChronoUnit.DAYS.between(today, dateTime.toLocalDate())
                )
            );
        }
    }
}
