package com.tripbler.backend.place.service;

import java.util.List;

import org.springframework.stereotype.Service;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.common.ratelimit.RateLimitBucket;
import com.tripbler.backend.place.client.TimeZoneClient;
import com.tripbler.backend.place.dto.TimeZoneResponse;

@Service
public class PlaceTimeZoneService {

    // 해상 시간대(바다·공해). 육지가 아니므로 "시간대 없음"(404)으로 보고, 앱은 기기 시간대로 저장한다.
    private static final String SEA_ZONE_PREFIX = "Etc/";

    // 장소 검색·상세와 따로 센다. 숫자는 RateLimitBucket의 초기 설정값.
    private static final List<RateLimitBucket> USER_LIMITS = List.of(
        RateLimitBucket.PLACE_TIMEZONE_USER_MINUTE,
        RateLimitBucket.PLACE_TIMEZONE_USER_DAY
    );

    private static final List<RateLimitBucket> GLOBAL_LIMITS = List.of(
        RateLimitBucket.PLACE_TIMEZONE_GLOBAL_HOUR,
        RateLimitBucket.PLACE_TIMEZONE_GLOBAL_DAY
    );

    private final TimeZoneClient timeZoneClient;
    private final AuthRateLimiter rateLimiter;

    public PlaceTimeZoneService(
        TimeZoneClient timeZoneClient,
        AuthRateLimiter rateLimiter
    ) {
        this.timeZoneClient = timeZoneClient;
        this.rateLimiter = rateLimiter;
    }

    // 한도를 넘으면 TooManyRequestsException(429)이고 조회하지 않는다.
    // 좌표 검증은 컨트롤러가 먼저 하므로 검증에 실패한 요청은 한도를 쓰지 않는다.
    // 경계가 겹치는 지역(분쟁 지역 등)은 이름순 첫 시간대를 준다. 같은 좌표는 늘 같은 결과다.
    public TimeZoneResponse findTimeZone(
        String userId,
        double latitude,
        double longitude
    ) {
        rateLimiter.acquireKeys(
            PlaceService.limitsFor(userId, USER_LIMITS, GLOBAL_LIMITS)
        );

        return timeZoneClient.findTimeZoneIds(latitude, longitude)
            .stream()
            .filter(id -> !id.startsWith(SEA_ZONE_PREFIX))
            .findFirst()
            .map(TimeZoneResponse::new)
            .orElseThrow(() -> new BusinessException(ErrorCode.TIME_ZONE_NOT_FOUND));
    }
}
