package com.tripbler.backend.place.controller;

import java.math.BigDecimal;
import java.util.regex.Pattern;

import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.place.dto.TimeZoneResponse;
import com.tripbler.backend.place.service.PlaceTimeZoneService;

// 로그인이 필요하다(SecurityConfig의 /api/v1/places/**). 고정 경로라 PlaceController의 /{placeId}보다 먼저 선택된다.
// 계약(docs/places-timezone-api.md)대로 좌표 오류는 빠짐·형식·범위 모두 400 INVALID_COORDINATES로 답하려고
// 좌표를 문자열로 받아 직접 검사한다(기본 바인딩 오류는 INVALID_REQUEST가 된다).
@RestController
@RequestMapping("/api/v1/places")
public class PlaceTimeZoneController {

    // 정상 좌표 표기보다 충분히 길다. 아주 긴 숫자 문자열은 해석하지 않고 거절한다.
    private static final int COORDINATE_MAX_LENGTH = 32;

    // ASCII 숫자로 된 십진수만 받는다(Java 정규식의 \d는 0-9만 뜻한다). 아랍-인도 숫자 같은 유니코드 숫자는
    // BigDecimal이 해석하지만 형식 오류로 막는다. 지수는 3자리까지(범위 밖 값은 아래 범위 검사가 막는다).
    private static final Pattern COORDINATE_FORMAT =
        Pattern.compile("[+-]?(\\d+(\\.\\d*)?|\\.\\d+)([eE][+-]?\\d{1,3})?");

    private static final BigDecimal LATITUDE_LIMIT = BigDecimal.valueOf(90);
    private static final BigDecimal LONGITUDE_LIMIT = BigDecimal.valueOf(180);

    private final PlaceTimeZoneService placeTimeZoneService;

    public PlaceTimeZoneController(PlaceTimeZoneService placeTimeZoneService) {
        this.placeTimeZoneService = placeTimeZoneService;
    }

    @GetMapping("/timezone")
    public TimeZoneResponse findTimeZone(
        @AuthenticationPrincipal Jwt jwt,
        @RequestParam(value = "lat", required = false) String latitude,
        @RequestParam(value = "lng", required = false) String longitude
    ) {
        double lat = parseCoordinate(latitude, LATITUDE_LIMIT);
        double lng = parseCoordinate(longitude, LONGITUDE_LIMIT);

        return placeTimeZoneService.findTimeZone(jwt.getSubject(), lat, lng);
    }

    // 빠짐, 빈 값, ASCII 십진수 아님(NaN·Infinity·16진수·유니코드 숫자 포함), 범위 밖(-limit~limit, 경계 포함)이면 400.
    // 오류 메시지에는 받은 값을 넣지 않는다(위치 정보).
    private static double parseCoordinate(String value, BigDecimal limit) {
        if (value == null || value.isBlank() || value.length() > COORDINATE_MAX_LENGTH) {
            throw invalidCoordinates();
        }

        String trimmed = value.strip();
        if (!COORDINATE_FORMAT.matcher(trimmed).matches()) {
            throw invalidCoordinates();
        }

        BigDecimal number = new BigDecimal(trimmed);

        if (number.abs().compareTo(limit) > 0) {
            throw invalidCoordinates();
        }

        return number.doubleValue();
    }

    private static BusinessException invalidCoordinates() {
        return new BusinessException(ErrorCode.INVALID_COORDINATES);
    }
}
