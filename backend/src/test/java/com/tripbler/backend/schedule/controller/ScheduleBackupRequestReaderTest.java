package com.tripbler.backend.schedule.controller;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;

import jakarta.servlet.ServletInputStream;
import jakarta.validation.Validation;
import jakarta.validation.Validator;
import jakarta.validation.ValidatorFactory;

import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockHttpServletRequest;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.schedule.service.ScheduleBackupPolicy;

import tools.jackson.databind.json.JsonMapper;

// 본문 읽기 시간 상한(N1). 가짜 시계를 써서 실제로 기다리지 않는다.
class ScheduleBackupRequestReaderTest {

    private static final long TIMEOUT_MS = 15_000;
    private static final String VALID = "{\"requestId\":\"8d3e1b2c-4a5f-4e6d-8c7b-9a0f1e2d3c4b\","
        + "\"schemaVersion\":2,\"payload\":\"{}\"}";
    private static final ValidatorFactory VALIDATORS = Validation.buildDefaultValidatorFactory();

    private final AtomicLong now = new AtomicLong();
    private final Validator validator = VALIDATORS.getValidator();
    private final ScheduleBackupRequestReader reader =
        new ScheduleBackupRequestReader(JsonMapper.builder().build(), validator, TIMEOUT_MS, now::get);

    @AfterAll
    static void closeValidators() {
        VALIDATORS.close();
    }

    // 실제 앱처럼 Content-Length를 알린 요청(길이 값 자체는 읽기 한도 판정에만 쓰인다).
    private static MockHttpServletRequest requestWith(InputStream input) {
        return requestWith(input, 1024);
    }

    private static MockHttpServletRequest requestWith(InputStream input, long contentLength) {
        return new MockHttpServletRequest("POST", "/api/v1/schedule-backups") {
            @Override
            public ServletInputStream getInputStream() {
                return TestBodyStreams.servletStream(input);
            }

            @Override
            public long getContentLengthLong() {
                return contentLength;
            }
        };
    }

    // 읽기 한 번마다 가짜 시계를 stepMillis 앞당기고 1바이트씩 주는 본문.
    private InputStream trickle(byte[] content, long stepMillis) {
        return TestBodyStreams.oneByteAtATime(content, () -> now.addAndGet(TimeUnit.MILLISECONDS.toNanos(stepMillis)));
    }

    @Test
    void 상한_안에_다_오면_조금씩_와도_읽는다() {
        byte[] content = VALID.getBytes(StandardCharsets.UTF_8);
        // 바이트마다 10ms, 전체 1초 남짓 → 상한(15초) 안.
        assertThat(reader.read(requestWith(trickle(content, 10))).schemaVersion()).isEqualTo(2);
    }

    @Test
    void 상한을_넘기면_끝까지_기다리지_않고_408() {
        byte[] content = VALID.getBytes(StandardCharsets.UTF_8);
        int[] reads = {0};
        InputStream counting = new InputStream() {
            private final InputStream inner = trickle(content, 5_000);

            @Override
            public int read() throws IOException {
                reads[0]++;
                return inner.read();
            }

            @Override
            public int read(byte[] buffer, int offset, int length) throws IOException {
                reads[0]++;
                return inner.read(buffer, offset, length);
            }
        };

        assertThatThrownBy(() -> reader.read(requestWith(counting)))
            .isInstanceOf(BusinessException.class)
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.SCHEDULE_BACKUP_UPLOAD_TIMEOUT);
        // 5초 × 4번째 읽기에서 15초를 넘어 끊는다(본문 전체를 읽지 않음).
        assertThat(reads[0]).isEqualTo(4);
    }

    @Test
    void 소켓_읽기_시간_제한도_408() {
        InputStream timingOut = new InputStream() {
            @Override
            public int read() throws IOException {
                throw new SocketTimeoutException();
            }
        };

        assertThatThrownBy(() -> reader.read(requestWith(timingOut)))
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.SCHEDULE_BACKUP_UPLOAD_TIMEOUT);
    }

    @Test
    void 상한_전의_다른_읽기_오류는_400() {
        InputStream broken = new InputStream() {
            @Override
            public int read() throws IOException {
                throw new IOException("reset");
            }
        };

        assertThatThrownBy(() -> reader.read(requestWith(broken)))
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.INVALID_SCHEDULE_BACKUP);
    }

    // 보안 재점검 중간 1: chunked처럼 길이를 알리지 않은 본문은 chunk 머리 해석 중 read()가 돌아오지 않아
    // 시간 상한을 피할 수 있으므로, 본문을 한 바이트도 읽지 않고 411로 거절한다.
    @Test
    void 길이를_알리지_않은_본문은_읽지_않고_411() {
        int[] reads = {0};
        InputStream body = new InputStream() {
            @Override
            public int read() {
                reads[0]++;
                return -1;
            }
        };
        MockHttpServletRequest unknownLength = requestWith(body, -1);

        assertThatThrownBy(() -> reader.read(unknownLength))
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.SCHEDULE_BACKUP_LENGTH_REQUIRED);
        assertThat(reads[0]).isZero();
    }

    @Test
    void 알린_길이가_1MiB를_넘으면_읽지_않고_413() {
        byte[] big = new byte[ScheduleBackupPolicy.MAX_REQUEST_BODY_BYTES + 10];

        assertThatThrownBy(() -> reader.read(requestWith(new ByteArrayInputStream(big), big.length)))
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.SCHEDULE_BACKUP_TOO_LARGE);
    }

    @Test
    void 알린_길이보다_실제_본문이_길어도_1MiB를_넘으면_413() {
        byte[] big = new byte[ScheduleBackupPolicy.MAX_REQUEST_BODY_BYTES + 10];

        assertThatThrownBy(() -> reader.read(requestWith(new ByteArrayInputStream(big), 10)))
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.SCHEDULE_BACKUP_TOO_LARGE);
    }
}
