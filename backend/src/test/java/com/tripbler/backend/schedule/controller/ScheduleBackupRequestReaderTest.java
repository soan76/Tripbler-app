package com.tripbler.backend.schedule.controller;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.UUID;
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
import com.tripbler.backend.schedule.dto.ScheduleBackupCreateRequest;
import com.tripbler.backend.schedule.service.ScheduleBackupPolicy;

import tools.jackson.databind.json.JsonMapper;

// 본문 읽기 시간 상한(N1). 가짜 시계를 써서 실제로 기다리지 않는다.
class ScheduleBackupRequestReaderTest {

    private static final long TIMEOUT_MS = 15_000;
    private static final String VALID = "{\"requestId\":\"8d3e1b2c-4a5f-4e6d-8c7b-9a0f1e2d3c4b\","
        + "\"schemaVersion\":2,\"payload\":\"{}\"}";
    // 기록 이름 길이 검사용: UTF-16 두 칸, 코드 포인트 하나.
    private static final String EMOJI = new String(Character.toChars(0x1F5FE));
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

    // 기록 이름(label): 선택, 문자열, 공백만 아님, 코드 포인트 1~60개.

    private ScheduleBackupCreateRequest readJson(String json) {
        byte[] content = json.getBytes(StandardCharsets.UTF_8);
        return reader.read(requestWith(new ByteArrayInputStream(content), content.length));
    }

    private static String withLabel(String labelJson) {
        return VALID.substring(0, VALID.length() - 1) + ",\"label\":" + labelJson + "}";
    }

    private static String quoted(String text) {
        return "\"" + text + "\"";
    }

    private void assertInvalid(String json) {
        assertThatThrownBy(() -> readJson(json))
            .isInstanceOf(BusinessException.class)
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.INVALID_SCHEDULE_BACKUP);
    }

    @Test
    void 이름이_없거나_null이면_이름_없이_읽는다() {
        assertThat(readJson(VALID).label()).isNull();
        assertThat(readJson(withLabel("null")).label()).isNull();
    }

    @Test
    void 이름은_코드_포인트_60개까지_받는다() {
        String sixtyEmoji = EMOJI.repeat(60);
        assertThat(sixtyEmoji.length()).isEqualTo(120);

        assertThat(readJson(withLabel(quoted("오사카 · 3/2~3/5"))).label()).isEqualTo("오사카 · 3/2~3/5");
        assertThat(readJson(withLabel(quoted("가".repeat(60)))).label()).hasSize(60);
        assertThat(readJson(withLabel(quoted(sixtyEmoji))).label()).isEqualTo(sixtyEmoji);
    }

    @Test
    void 이름이_61자면_400() {
        assertInvalid(withLabel(quoted("가".repeat(61))));
        assertInvalid(withLabel(quoted(EMOJI.repeat(61))));
    }

    @Test
    void 이름이_비었거나_공백뿐이면_400() {
        assertInvalid(withLabel(quoted("")));
        assertInvalid(withLabel(quoted("   ")));
        assertInvalid(withLabel(quoted("\\t\\n")));
    }

    @Test
    void 이름이_문자열이_아니면_400() {
        assertInvalid(withLabel("123"));
        assertInvalid(withLabel("true"));
        assertInvalid(withLabel("[\"a\"]"));
        assertInvalid(withLabel("{\"a\":\"b\"}"));
    }

    // 여러 개 삭제 본문 {"backupIds":[...]}: 배열, 1~50개, 모두 UUID 문자열, 중복 없음(대소문자만 달라도 중복).

    private static final String ID_A = "4f0c2a6e-3b8d-4c1a-9e57-1f2d3c4b5a69";
    private static final String ID_B = "8d3e1b2c-4a5f-4e6d-8c7b-9a0f1e2d3c4b";

    private List<UUID> readIds(String json) {
        byte[] content = json.getBytes(StandardCharsets.UTF_8);
        return reader.readBackupIds(requestWith(new ByteArrayInputStream(content), content.length));
    }

    private static String idsJson(int count) {
        StringBuilder json = new StringBuilder("{\"backupIds\":[");
        for (int i = 0; i < count; i++) {
            json.append(i == 0 ? "" : ",").append('"').append(UUID.randomUUID()).append('"');
        }
        return json.append("]}").toString();
    }

    private void assertInvalidIds(String json) {
        assertThatThrownBy(() -> readIds(json))
            .isInstanceOf(BusinessException.class)
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.INVALID_SCHEDULE_BACKUP);
    }

    @Test
    void 삭제할_id를_보낸_순서대로_읽는다() {
        assertThat(readIds("{\"backupIds\":[\"" + ID_B + "\",\"" + ID_A.toUpperCase() + "\"]}"))
            .containsExactly(UUID.fromString(ID_B), UUID.fromString(ID_A));
        assertThat(readIds(idsJson(ScheduleBackupPolicy.MAX_BACKUPS))).hasSize(50);
    }

    @Test
    void 삭제할_id가_0개거나_51개면_400() {
        assertInvalidIds(idsJson(0));
        assertInvalidIds(idsJson(ScheduleBackupPolicy.MAX_BACKUPS + 1));
    }

    @Test
    void 삭제할_id가_겹치면_대소문자만_달라도_400() {
        assertInvalidIds("{\"backupIds\":[\"" + ID_A + "\",\"" + ID_A + "\"]}");
        assertInvalidIds("{\"backupIds\":[\"" + ID_A + "\",\"" + ID_A.toUpperCase() + "\"]}");
    }

    @Test
    void 삭제할_id가_UUID_문자열이_아니면_400() {
        assertInvalidIds("{\"backupIds\":[\"../x\"]}");
        // UUID.fromString은 받아 주지만 UUID 형식이 아님
        assertInvalidIds("{\"backupIds\":[\"1-1-1-1-1\"]}");
        assertInvalidIds("{\"backupIds\":[\"" + ID_A + "0\"]}");
        assertInvalidIds("{\"backupIds\":[123]}");
        assertInvalidIds("{\"backupIds\":[null]}");
        assertInvalidIds("{\"backupIds\":[[\"" + ID_A + "\"]]}");
    }

    @Test
    void backupIds가_없거나_배열이_아니면_400() {
        assertInvalidIds("{}");
        assertInvalidIds("{\"backupIds\":null}");
        assertInvalidIds("{\"backupIds\":\"" + ID_A + "\"}");
        assertInvalidIds("{\"backupIds\":{\"0\":\"" + ID_A + "\"}}");
        assertInvalidIds("[\"" + ID_A + "\"]");
        assertInvalidIds("not json");
        assertInvalidIds("");
    }

    @Test
    void 삭제_본문도_길이를_알려야_하고_한도를_넘으면_413() {
        MockHttpServletRequest unknownLength = requestWith(new ByteArrayInputStream(new byte[0]), -1);
        assertThatThrownBy(() -> reader.readBackupIds(unknownLength))
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.SCHEDULE_BACKUP_LENGTH_REQUIRED);

        byte[] big = new byte[ScheduleBackupPolicy.MAX_DELETE_BODY_BYTES + 1];
        assertThatThrownBy(() -> reader.readBackupIds(requestWith(new ByteArrayInputStream(big), big.length)))
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.SCHEDULE_BACKUP_TOO_LARGE);
        assertThatThrownBy(() -> reader.readBackupIds(requestWith(new ByteArrayInputStream(big), 10)))
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(ErrorCode.SCHEDULE_BACKUP_TOO_LARGE);
    }
}
