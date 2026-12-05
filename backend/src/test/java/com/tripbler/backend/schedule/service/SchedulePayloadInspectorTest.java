package com.tripbler.backend.schedule.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;

import tools.jackson.databind.json.JsonMapper;

class SchedulePayloadInspectorTest {

    private final SchedulePayloadInspector inspector = new SchedulePayloadInspector(new JsonMapper());

    @Test
    void 일정과_보관함_개수와_UTF8_크기를_센다() {
        String payload = "{\"version\":2,\"items\":[{\"t\":\"가\"},{}],\"archived\":[{}]}";

        SchedulePayloadInspector.Result result = inspector.inspect(payload, 2);

        assertThat(result.itemCount()).isEqualTo(2);
        assertThat(result.archivedCount()).isEqualTo(1);
        assertThat(result.sizeBytes()).isEqualTo(payload.getBytes(java.nio.charset.StandardCharsets.UTF_8).length);
    }

    @Test
    void 예전_형식_버전1은_보관함_없이_받는다() {
        SchedulePayloadInspector.Result result = inspector.inspect("{\"version\":1,\"items\":[{}]}", 1);

        assertThat(result.archivedCount()).isZero();
    }

    @ParameterizedTest
    @ValueSource(strings = {
        "not json",
        "[]",
        "\"text\"",
        "{\"items\":[{}]}",
        "{\"version\":\"2\",\"items\":[{}]}",
        "{\"version\":2.5,\"items\":[{}]}",
        "{\"version\":1,\"items\":[{}]}",
        "{\"version\":2}",
        "{\"version\":2,\"items\":{}}",
        "{\"version\":2,\"items\":[{}],\"archived\":{}}",
        "{\"version\":2,\"items\":[],\"archived\":[]}",
        "{\"version\":2,\"items\":[{}]",
        "{\"version\":2,\"items\":[{}]} x",
        "{\"version\":2,\"items\":[{}]} {}",
        "{\"version\":2,\"items\":[{}],\"items\":\"x\"}",
        "{\"version\":2,\"items\":[{}],\"archived\":null}",
        "{\"version\":2.0,\"items\":[{}]}",
        "{\"version\":99999999999,\"items\":[{}]}",
        "{\"version\":2,\"items\":[{}],\"extra\":{\"items\":[]}",
        "",
        "null"
    })
    void 형식이_틀리거나_비었으면_400(String payload) {
        assertError(payload, 2, ErrorCode.INVALID_SCHEDULE_BACKUP);
    }

    // 스트리밍 검사로 바꾼 뒤에도 트리 검사(readTree)와 같게 판정하는지 확인한다(2026-12-03 실측한 기존 동작).
    @Test
    void 키가_겹치면_마지막_값을_보고_중첩된_값은_세지_않는다() {
        assertThat(inspector.inspect("{\"version\":2,\"items\":\"x\",\"items\":[{}]}", 2).itemCount())
            .isEqualTo(1);
        assertThat(inspector.inspect("{\"version\":2,\"items\":[1,[2],{\"a\":[3]}]}", 2).itemCount())
            .isEqualTo(3);
        SchedulePayloadInspector.Result nested =
            inspector.inspect("{\"extra\":{\"items\":[],\"version\":9},\"version\":2,\"items\":[{}]}", 2);
        assertThat(nested.itemCount()).isEqualTo(1);
        assertThat(inspector.inspect("  {\"version\":2,\"items\":[{}]}  ", 2).itemCount()).isEqualTo(1);
    }

    @Test
    void 형식_버전3은_받는다() {
        SchedulePayloadInspector.Result result = inspector.inspect("{\"version\":3,\"items\":[{}]}", 3);

        assertThat(result.itemCount()).isEqualTo(1);
        assertThat(result.archivedCount()).isZero();
    }

    @ParameterizedTest
    @ValueSource(ints = {0, -1, 4})
    void 서버가_모르는_형식_버전은_거절한다(int schemaVersion) {
        assertError("{\"version\":2,\"items\":[{}]}", schemaVersion, ErrorCode.UNSUPPORTED_SCHEDULE_BACKUP_VERSION);
    }

    @Test
    void 원문이_512KiB를_넘으면_413() {
        String padding = "가".repeat(ScheduleBackupPolicy.MAX_PAYLOAD_BYTES / 3);
        String payload = "{\"version\":2,\"items\":[{\"memo\":\"" + padding + "\"}]}";

        assertError(payload, 2, ErrorCode.SCHEDULE_BACKUP_TOO_LARGE);
    }

    @Test
    void 일정이_1000개를_넘으면_413이고_1000개는_받는다() {
        assertThat(inspector.inspect(payloadWith(999, 1), 2).itemCount()).isEqualTo(999);
        assertError(payloadWith(1000, 1), 2, ErrorCode.SCHEDULE_BACKUP_TOO_LARGE);
    }

    private static String payloadWith(int items, int archived) {
        return "{\"version\":2,\"items\":[" + "{},".repeat(items - 1) + "{}],\"archived\":["
            + "{},".repeat(archived - 1) + "{}]}";
    }

    private void assertError(String payload, int schemaVersion, ErrorCode code) {
        assertThatThrownBy(() -> inspector.inspect(payload, schemaVersion))
            .isInstanceOf(BusinessException.class)
            .extracting(e -> ((BusinessException) e).getErrorCode())
            .isEqualTo(code);
    }
}
