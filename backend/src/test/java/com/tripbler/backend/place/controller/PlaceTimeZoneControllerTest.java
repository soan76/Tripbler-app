package com.tripbler.backend.place.controller;

import static org.mockito.ArgumentMatchers.anyDouble;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.tripbler.backend.common.config.SecurityConfig;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.GlobalExceptionHandler;
import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.security.CustomAccessDeniedHandler;
import com.tripbler.backend.common.security.CustomAuthenticationEntryPoint;
import com.tripbler.backend.place.dto.TimeZoneResponse;
import com.tripbler.backend.place.service.PlaceService;
import com.tripbler.backend.place.service.PlaceTimeZoneService;

// 실제 SecurityConfig로 로그인 필요 여부와 /{placeId}보다 먼저 선택되는지도 함께 확인한다.
@WebMvcTest({PlaceTimeZoneController.class, PlaceController.class})
@Import({
    GlobalExceptionHandler.class,
    SecurityConfig.class,
    CustomAuthenticationEntryPoint.class,
    CustomAccessDeniedHandler.class
})
class PlaceTimeZoneControllerTest {

    private static final String PATH = "/api/v1/places/timezone";

    @Autowired
    private MockMvc mockMvc;

    @MockitoBean
    private PlaceTimeZoneService placeTimeZoneService;

    @MockitoBean
    private PlaceService placeService;

    @MockitoBean
    private JwtDecoder jwtDecoder;

    @Test
    void 좌표로_시간대_ID만_돌려준다() throws Exception {
        when(placeTimeZoneService.findTimeZone("user", 48.8606, 2.3376))
            .thenReturn(new TimeZoneResponse("Europe/Paris"));

        mockMvc.perform(get(PATH).with(jwt()).param("lat", "48.8606").param("lng", "2.3376"))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.timeZoneId").value("Europe/Paris"))
            .andExpect(jsonPath("$.length()").value(1));

        // 상세 조회(/{placeId} = "timezone")로 가지 않는다.
        verifyNoInteractions(placeService);
    }

    @Test
    void 토큰이_없으면_401이고_조회하지_않는다() throws Exception {
        mockMvc.perform(get(PATH).param("lat", "48.8606").param("lng", "2.3376"))
            .andExpect(status().isUnauthorized())
            .andExpect(jsonPath("$.code").value("UNAUTHORIZED"));

        verifyNoInteractions(placeTimeZoneService);
    }

    @ParameterizedTest
    @CsvSource({
        "+45., -.5, 45.0, -0.5",
        "90, 180, 90.0, 180.0",
        "-90, -180, -90.0, -180.0",
        "' 37.5 ', 1e2, 37.5, 100.0"
    })
    void 경계값과_앞뒤_공백은_허용한다(
        String lat,
        String lng,
        double expectedLat,
        double expectedLng
    ) throws Exception {
        when(placeTimeZoneService.findTimeZone("user", expectedLat, expectedLng))
            .thenReturn(new TimeZoneResponse("Asia/Seoul"));

        mockMvc.perform(get(PATH).with(jwt()).param("lat", lat).param("lng", lng))
            .andExpect(status().isOk());

        verify(placeTimeZoneService).findTimeZone("user", expectedLat, expectedLng);
    }

    // 빈 문자열 대신 '<none>'은 파라미터를 아예 보내지 않는 경우다.
    @ParameterizedTest
    @CsvSource({
        "<none>, 2.3",
        "48.8, <none>",
        "'', 2.3",
        "'   ', 2.3",
        "NaN, 2.3",
        "Infinity, 2.3",
        "abc, 2.3",
        "0x10, 2.3",
        "90.0001, 2.3",
        "-90.0001, 2.3",
        "48.8, 180.0001",
        "48.8, -181",
        "1e400, 2.3",
        "000000000000000000000000000000001, 2.3",
        "1e1000, 2.3",
        "'٤٥.5', 2.3",
        "48.8, '۲.۳'",
        "'４５', 2.3",
        "'४५', 2.3",
        "1.2.3, 2.3",
        "'.', 2.3",
        "'+', 2.3"
    })
    void 좌표가_틀리면_400_INVALID_COORDINATES이고_한도를_쓰지_않는다(
        String lat,
        String lng
    ) throws Exception {
        var request = get(PATH).with(jwt());
        if (!"<none>".equals(lat)) {
            request = request.param("lat", lat);
        }
        if (!"<none>".equals(lng)) {
            request = request.param("lng", lng);
        }

        mockMvc.perform(request)
            .andExpect(status().isBadRequest())
            .andExpect(jsonPath("$.code").value("INVALID_COORDINATES"))
            .andExpect(jsonPath("$.path").value(PATH));

        verifyNoInteractions(placeTimeZoneService);
    }

    @Test
    void 같은_좌표_파라미터가_여러_번_오면_400이다() throws Exception {
        mockMvc.perform(get(PATH).with(jwt()).param("lat", "1", "2").param("lng", "2"))
            .andExpect(status().isBadRequest())
            .andExpect(jsonPath("$.code").value("INVALID_COORDINATES"));

        verifyNoInteractions(placeTimeZoneService);
    }

    @Test
    void 시간대가_없으면_404_TIME_ZONE_NOT_FOUND() throws Exception {
        when(placeTimeZoneService.findTimeZone(anyString(), anyDouble(), anyDouble()))
            .thenThrow(new BusinessException(ErrorCode.TIME_ZONE_NOT_FOUND));

        mockMvc.perform(get(PATH).with(jwt()).param("lat", "0").param("lng", "-140"))
            .andExpect(status().isNotFound())
            .andExpect(jsonPath("$.code").value("TIME_ZONE_NOT_FOUND"));
    }

    @Test
    void 한도를_넘으면_429와_Retry_After() throws Exception {
        when(placeTimeZoneService.findTimeZone(anyString(), anyDouble(), anyDouble()))
            .thenThrow(new TooManyRequestsException(42));

        mockMvc.perform(get(PATH).with(jwt()).param("lat", "1").param("lng", "2"))
            .andExpect(status().isTooManyRequests())
            .andExpect(header().string("Retry-After", "42"))
            .andExpect(jsonPath("$.code").value("TOO_MANY_REQUESTS"));
    }

    @Test
    void 데이터를_쓸_수_없으면_502_TIME_ZONE_UNAVAILABLE() throws Exception {
        when(placeTimeZoneService.findTimeZone(anyString(), anyDouble(), anyDouble()))
            .thenThrow(new BusinessException(ErrorCode.TIME_ZONE_UNAVAILABLE));

        mockMvc.perform(get(PATH).with(jwt()).param("lat", "1").param("lng", "2"))
            .andExpect(status().isBadGateway())
            .andExpect(jsonPath("$.code").value("TIME_ZONE_UNAVAILABLE"));
    }
}
