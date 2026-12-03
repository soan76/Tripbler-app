package com.tripbler.backend.schedule.dto;

import java.util.UUID;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;

// payload는 앱의 SchedulePayload.encode 결과 문자열 그대로다. 서버는 다시 직렬화하지 않는다.
// deviceLabel은 기기 종류만 받는다(기기 이름·모델 같은 식별 정보는 받지 않음).
public record ScheduleBackupCreateRequest(
    @NotNull UUID requestId,
    @NotNull Integer schemaVersion,
    @NotNull String payload,
    @Pattern(regexp = "Android|iOS") String deviceLabel
) {
}
