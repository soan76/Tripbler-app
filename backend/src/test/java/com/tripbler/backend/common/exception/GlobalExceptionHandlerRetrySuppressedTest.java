package com.tripbler.backend.common.exception;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.http.ResponseEntity;
import org.springframework.mock.web.MockHttpServletRequest;

// 재시도를 멈춘 동안의 502는 요청마다 ERROR·스택을 남기지 않는다. 실제 실패의 502는 지금처럼 ERROR로 남긴다.
@ExtendWith(OutputCaptureExtension.class)
class GlobalExceptionHandlerRetrySuppressedTest {

    private static final String PATH = "/api/v1/places/timezone";

    private final GlobalExceptionHandler handler = new GlobalExceptionHandler();

    @Test
    void 재시도_억제_오류는_502로_답하고_ERROR_로그를_남기지_않는다(CapturedOutput output) {
        ResponseEntity<ErrorResponse> response = handler.handleBusinessException(
            new RetrySuppressedException(ErrorCode.TIME_ZONE_UNAVAILABLE),
            request()
        );

        assertEquals(502, response.getStatusCode().value());
        assertEquals("TIME_ZONE_UNAVAILABLE", response.getBody().code());
        assertEquals(ErrorCode.TIME_ZONE_UNAVAILABLE.getMessage(), response.getBody().message());
        assertFalse(output.getAll().contains("Business exception"));
        assertFalse(output.getAll().contains("RetrySuppressedException"));
    }

    @Test
    void 실제_실패의_502는_ERROR와_원인을_남긴다(CapturedOutput output) {
        handler.handleBusinessException(
            new BusinessException(
                ErrorCode.TIME_ZONE_UNAVAILABLE,
                ErrorCode.TIME_ZONE_UNAVAILABLE.getMessage(),
                new IllegalStateException("resource missing")
            ),
            request()
        );

        assertTrue(output.getAll().contains("Business exception: code=TIME_ZONE_UNAVAILABLE"));
        assertTrue(output.getAll().contains("resource missing"));
    }

    private static MockHttpServletRequest request() {
        MockHttpServletRequest request = new MockHttpServletRequest("GET", PATH);
        request.setQueryString("lat=1&lng=2");
        return request;
    }
}
