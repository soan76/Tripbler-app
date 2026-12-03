package com.tripbler.backend.place.dto;

// 좌표의 IANA 시간대 ID(예: Europe/Paris). 시차는 담지 않는다.
// 시차는 날짜(서머타임)에 따라 달라지므로 앱이 일정 날짜 기준으로 계산한다.
public record TimeZoneResponse(String timeZoneId) {
}
