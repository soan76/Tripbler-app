package com.tripbler.backend.place.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.anyDouble;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.List;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.common.ratelimit.TestRateLimiters;
import com.tripbler.backend.place.client.PlaceClient;
import com.tripbler.backend.place.client.TimeZoneClient;

@ExtendWith(MockitoExtension.class)
class PlaceTimeZoneServiceTest {

    @Mock
    private TimeZoneClient timeZoneClient;

    @Mock
    private PlaceClient placeClient;

    private AuthRateLimiter rateLimiter;
    private PlaceTimeZoneService service;

    @BeforeEach
    void setUp() {
        rateLimiter = TestRateLimiters.withClock(
            Clock.fixed(Instant.parse("2026-12-03T00:00:00Z"), ZoneOffset.UTC)
        );
        service = new PlaceTimeZoneService(timeZoneClient, rateLimiter);
    }

    @Test
    void 육지_시간대를_돌려준다() {
        when(timeZoneClient.findTimeZoneIds(48.8606, 2.3376)).thenReturn(List.of("Europe/Paris"));

        assertEquals("Europe/Paris", service.findTimeZone("u1", 48.8606, 2.3376).timeZoneId());
    }

    @Test
    void 겹치는_지역은_해상_시간대를_빼고_이름순_첫_시간대() {
        when(timeZoneClient.findTimeZoneIds(1, 2))
            .thenReturn(List.of("Asia/Shanghai", "Asia/Urumqi", "Etc/GMT-8"));

        assertEquals("Asia/Shanghai", service.findTimeZone("u1", 1, 2).timeZoneId());
    }

    @Test
    void 바다_해상_시간대만_있으면_404() {
        when(timeZoneClient.findTimeZoneIds(0, -140)).thenReturn(List.of("Etc/GMT+9"));

        BusinessException exception = assertThrows(
            BusinessException.class,
            () -> service.findTimeZone("u1", 0, -140)
        );
        assertEquals(ErrorCode.TIME_ZONE_NOT_FOUND, exception.getErrorCode());
    }

    @Test
    void 결과가_없으면_404() {
        when(timeZoneClient.findTimeZoneIds(0, 0)).thenReturn(List.of());

        BusinessException exception = assertThrows(
            BusinessException.class,
            () -> service.findTimeZone("u1", 0, 0)
        );
        assertEquals(ErrorCode.TIME_ZONE_NOT_FOUND, exception.getErrorCode());
    }

    @Test
    void 사용자_1분_한도를_넘으면_429이고_조회하지_않는다() {
        when(timeZoneClient.findTimeZoneIds(anyDouble(), anyDouble())).thenReturn(List.of("Asia/Seoul"));

        for (int i = 0; i < 20; i++) {
            service.findTimeZone("u1", 37.5, 127);
        }

        assertThrows(TooManyRequestsException.class, () -> service.findTimeZone("u1", 37.5, 127));
        verify(timeZoneClient, times(20)).findTimeZoneIds(anyDouble(), anyDouble());

        // 다른 사용자는 영향을 받지 않는다.
        assertEquals("Asia/Seoul", service.findTimeZone("u2", 37.5, 127).timeZoneId());
    }

    @Test
    void 장소_검색_한도와_따로_센다() {
        when(timeZoneClient.findTimeZoneIds(anyDouble(), anyDouble())).thenReturn(List.of("Asia/Seoul"));
        when(placeClient.searchText("경복궁", null, null)).thenReturn(List.of());
        PlaceService placeService = new PlaceService(placeClient, rateLimiter);

        for (int i = 0; i < 10; i++) {
            placeService.searchText("u1", "경복궁", null, null);
        }
        assertThrows(TooManyRequestsException.class, () -> placeService.searchText("u1", "경복궁", null, null));

        assertEquals("Asia/Seoul", service.findTimeZone("u1", 37.5, 127).timeZoneId());
    }
}
