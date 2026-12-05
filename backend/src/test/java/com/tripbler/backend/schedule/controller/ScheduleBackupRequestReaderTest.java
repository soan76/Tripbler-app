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
        // UTF-16 단위가 상한의 2배(120)를 넘는 긴 이름은 코드 포인트를 세기 전에 거절한다.
        assertInvalid(withLabel(quoted("a".repeat(121))));
        assertInvalid(withLabel(quoted("가".repeat(10_000))));
    }

    @Test
    void 이름이_비었거나_공백뿐이면_400() {
        assertInvalid(withLabel(quoted("")));
        assertInvalid(withLabel(quoted("   ")));
        assertInvalid(withLabel(quoted("\\t\\n")));
    }

    // 기록 이름 문자 검사(보안 점검 L1·L2). JSON 이스케이프로 보내 테스트 소스에 보이지 않는 문자를 두지 않는다.

    @Test
    void 이름에_제어_문자나_줄_구분_문자가_있으면_400() {
        assertInvalid(withLabel(quoted("\\u0000")));
        assertInvalid(withLabel(quoted("도쿄\\u0000")));
        assertInvalid(withLabel(quoted("도쿄\\n오사카")));
        assertInvalid(withLabel(quoted("도쿄\\t오사카")));
        assertInvalid(withLabel(quoted("도쿄\\u007F")));
        assertInvalid(withLabel(quoted("도쿄\\u0085")));
        assertInvalid(withLabel(quoted("도쿄\\u2028오사카")));
        assertInvalid(withLabel(quoted("도쿄\\u2029오사카")));
    }

    @Test
    void 짝_없는_서로게이트는_400() {
        // Jackson은 짝 없는 서로게이트 이스케이프를 그대로 문자열에 넣는다(그래서 이름 검사에서 막아야 한다).
        assertThat(JsonMapper.builder().build().readTree("\"\\uD800\"").asString()).isEqualTo("\uD800");

        assertInvalid(withLabel(quoted("\\uD800")));
        assertInvalid(withLabel(quoted("도쿄\\uD83D")));
        assertInvalid(withLabel(quoted("\\uDC00도쿄")));
        assertInvalid(withLabel(quoted("도쿄\\uDE00\\uD83D")));
    }

    @Test
    void 보이는_글자가_하나도_없으면_400() {
        assertInvalid(withLabel(quoted("\\u00A0")));
        assertInvalid(withLabel(quoted("\\u3000 \\u00A0")));
        assertInvalid(withLabel(quoted("\\u3164")));
        assertInvalid(withLabel(quoted("\\u3164\\u3164 ")));
        assertInvalid(withLabel(quoted("\\u115F\\u1160")));
        assertInvalid(withLabel(quoted("\\uFFA0")));
        assertInvalid(withLabel(quoted("\\u2800")));
        assertInvalid(withLabel(quoted("\\u0301")));
        assertInvalid(withLabel(quoted("\\uFE0F")));
        // 서식 문자(Cf)만 있는 이름
        assertInvalid(withLabel(quoted("\\u200D")));
        assertInvalid(withLabel(quoted("\\u200D\\u200D")));
        assertInvalid(withLabel(quoted("\\u200B")));
        assertInvalid(withLabel(quoted("\\u200C")));
        assertInvalid(withLabel(quoted("\\u2066\\u2069")));
        assertInvalid(withLabel(quoted("\\uFEFF")));
        assertInvalid(withLabel(quoted("\\uDB40\\uDC67\\uDB40\\uDC7F")));
        assertInvalid(withLabel(quoted(" \\u200D\\u00A0\\u0301")));
    }

    @Test
    void 공백이_섞인_이름과_이모지_시퀀스는_받는다() {
        String family = "\uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC67\u200D\uD83D\uDC66";
        String rainbowFlag = "\uD83C\uDFF3\uFE0F\u200D\uD83C\uDF08";
        String technologist = "\uD83D\uDC69\uD83C\uDFFD\u200D\uD83D\uDCBB";
        String heartOnFire = "\u2764\uFE0F\u200D\uD83D\uDD25";
        String englandFlag = "\uD83C\uDFF4\uDB40\uDC67\uDB40\uDC62\uDB40\uDC65\uDB40\uDC6E\uDB40\uDC67\uDB40\uDC7F";
        // Unicode 14 이후 이모지: Java 17은 U+1FAF1·U+1FAF2를 미할당(Cn)으로 본다.
        String handshake = "\uD83E\uDEF1\uD83C\uDFFB\u200D\uD83E\uDEF2\uD83C\uDFFC";
        // ZWJ 뒤가 화살표(Sm)인 이모지
        String headShake = "\uD83D\uDE42\u200D\u2194\uFE0F";

        assertAccepted("  도쿄 여행  ");
        assertAccepted("도쿄\u00A0여행");
        assertAccepted("\u3000도쿄");
        assertAccepted("가족 " + family);
        assertAccepted(rainbowFlag);
        assertAccepted(technologist);
        assertAccepted(heartOnFire + " 오사카");
        assertAccepted("런던 " + englandFlag);
        assertAccepted("☕\uFE0F 카페");
        assertAccepted(handshake);
        assertAccepted("회의 " + handshake);
        assertAccepted(headShake);
    }

    @Test
    void 서식_문자와_다른_문자권_이름은_보이는_글자와_함께면_받는다() {
        // 페르시아어 ZWNJ(U+200C), 아랍어, 히브리어, 방향 표시(U+200F)
        assertAccepted("\u0645\u06CC\u200C\u062E\u0648\u0627\u0647\u0645");
        assertAccepted("\u062F\u0628\u064A");
        assertAccepted("\u05EA\u05DC \u05D0\u05D1\u05D9\u05D1");
        assertAccepted("\u062F\u0628\u064A\u200F 2024");
        // 이모지 밖의 ZWJ, 깃발 밖의 태그 문자, 방향 바꿈·BOM도 보이는 글자가 있으면 받는다.
        assertAccepted("도\u200D쿄");
        assertAccepted("\u200D도쿄");
        assertAccepted("도쿄\uDB40\uDC67");
        assertAccepted("abc\u202Etxt");
        assertAccepted("\u2066도쿄\u2069");
        assertAccepted("\uFEFF도쿄");
        // 결합 문자·변형 선택자
        assertAccepted("e\u0301te\u0301");
        assertAccepted("a\uFE00");
    }

    private void assertAccepted(String label) {
        assertThat(readJson(withLabel(quoted(label))).label()).isEqualTo(label);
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
