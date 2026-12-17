package com.tripbler.backend.place.dto;

public record PlaceResponse(
    String id,
    String name,
    // Google 응답에 위치가 없으면 둘 다 null이다.
    Double latitude,
    Double longitude,
    String address,
    Double rating,
    String category,
    Boolean openNow,
    // 상세 조회에만 있다. 검색·주변 응답에서는 null이다.
    OpeningHoursResponse openingHours
) {
}