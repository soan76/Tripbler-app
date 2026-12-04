package com.tripbler.backend.schedule.dto;

import java.util.UUID;

import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;

import com.tripbler.backend.schedule.dto.ScheduleBackupCreateRequest.StrictString;

import tools.jackson.core.JsonParser;
import tools.jackson.core.JsonToken;
import tools.jackson.databind.DeserializationContext;
import tools.jackson.databind.annotation.JsonDeserialize;
import tools.jackson.databind.deser.std.StdDeserializer;

// payload는 앱의 SchedulePayload.encode 결과 문자열 그대로다. 서버는 다시 직렬화하지 않는다.
// deviceLabel은 기기 종류만 받는다(기기 이름·모델 같은 식별 정보는 받지 않음).
// label은 사용자가 붙인 기록 이름(선택). 서버는 암호화해 보관한다. 길이·공백 검사는 ScheduleBackupRequestReader가 한다
// (코드 포인트로 세므로 UTF-16 길이를 세는 @Size를 쓰지 않음).
public record ScheduleBackupCreateRequest(
    @NotNull UUID requestId,
    @NotNull Integer schemaVersion,
    @NotNull String payload,
    @Pattern(regexp = "Android|iOS") String deviceLabel,
    @JsonDeserialize(using = StrictString.class) String label
) {

    // 문자열만 받는다. Jackson 기본값은 숫자·true를 "42"·"true"로 바꿔 받으므로 그대로 두면 잘못된 값이 통과한다.
    // JSON null은 이 역직렬화기를 거치지 않고 null이 된다.
    public static final class StrictString extends StdDeserializer<String> {

        public StrictString() {
            super(String.class);
        }

        @Override
        public String deserialize(JsonParser parser, DeserializationContext context) {
            if (parser.currentToken() != JsonToken.VALUE_STRING) {
                return (String) context.handleUnexpectedToken(String.class, parser);
            }
            return parser.getString();
        }
    }
}
