package com.tripbler.backend.place.dto;

import java.util.List;

public record GoogleNearbySearchResponse(
    List<GooglePlace> places
) {

    public record GooglePlace(
        String id,
        LocalizedText displayName,
        Location location,
        String formattedAddress,
        Double rating,
        String primaryType,
        OpeningHours currentOpeningHours,
        // 상세 조회에서만 요청한다.
        TimeZone timeZone
    ) {
    }

    public record LocalizedText(
        String text,
        String languageCode
    ) {
    }

    // Google이 빈 location 객체나 한쪽 좌표만 보낼 수 있어 null을 허용한다.
    // 원시 double이면 역직렬화가 실패하거나 (0, 0)이 될 수 있다.
    public record Location(
        Double latitude,
        Double longitude
    ) {
    }

    // openNow 외의 값은 상세 조회에서만 요청한다.
    // 시각은 RFC 3339 문자열 그대로 받는다. 형식이 틀려도 조회 전체를 실패시키지 않는다.
    public record OpeningHours(
        Boolean openNow,
        String nextCloseTime,
        String nextOpenTime,
        List<Period> periods
    ) {

        public record Period(
            Point open,
            Point close
        ) {
        }

        // truncated: 조회 범위(7일)에서 잘린 자리라 실제 시작·종료 시각이 아니다.
        public record Point(
            Date date,
            Integer hour,
            Integer minute,
            Boolean truncated
        ) {
        }

        public record Date(
            Integer year,
            Integer month,
            Integer day
        ) {
        }
    }

    public record TimeZone(
        String id
    ) {
    }
}