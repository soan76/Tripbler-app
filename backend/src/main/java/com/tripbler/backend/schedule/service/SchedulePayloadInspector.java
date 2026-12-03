package com.tripbler.backend.schedule.service;

import java.nio.charset.StandardCharsets;

import org.springframework.stereotype.Component;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;

import tools.jackson.core.JacksonException;
import tools.jackson.core.JsonParser;
import tools.jackson.core.JsonToken;
import tools.jackson.databind.ObjectMapper;

// 앱의 일정 저장값(SchedulePayload: {"version", "items": [...], "archived": [...]})의 겉모양만 검사한다.
// 항목 하나하나의 필드는 보지 않는다(앱이 읽을 때 틀린 항목을 버린다). 원문은 바꾸지 않는다.
// 최대 512 KiB 원문의 트리를 메모리에 만들지 않도록 스트리밍 파서로 최상위 키만 읽는다.
@Component
public class SchedulePayloadInspector {

    private final ObjectMapper objectMapper;

    public SchedulePayloadInspector(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    public Result inspect(String payload, int schemaVersion) {
        if (schemaVersion < 1 || schemaVersion > ScheduleBackupPolicy.MAX_SCHEMA_VERSION) {
            throw new BusinessException(ErrorCode.UNSUPPORTED_SCHEDULE_BACKUP_VERSION);
        }

        int sizeBytes = payload.getBytes(StandardCharsets.UTF_8).length;
        if (sizeBytes > ScheduleBackupPolicy.MAX_PAYLOAD_BYTES) {
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_TOO_LARGE);
        }

        Counts counts;
        try (JsonParser parser = objectMapper.createParser(payload)) {
            counts = readTopLevel(parser, schemaVersion);
        } catch (JacksonException exception) {
            // 예외 메시지에 원문 일부가 들어갈 수 있어 남기지 않는다.
            throw invalid();
        }

        int itemCount = counts.items;
        int archivedCount = Math.max(counts.archived, 0);
        if (itemCount + archivedCount == 0) {
            throw invalid();
        }
        if (itemCount + archivedCount > ScheduleBackupPolicy.MAX_ENTRIES) {
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_TOO_LARGE);
        }

        return new Result(itemCount, archivedCount, sizeBytes);
    }

    // 트리(readTree)를 만들지 않고 최상위 키만 훑는다. 판정은 예전 트리 검사와 같다:
    // 루트는 객체, 키가 겹치면 마지막 값, 중첩된 값은 건너뜀, 루트 뒤에 다른 값이 있으면 틀림.
    private static Counts readTopLevel(JsonParser parser, int schemaVersion) {
        if (parser.nextToken() != JsonToken.START_OBJECT) {
            throw invalid();
        }

        Boolean versionMatches = null;
        Counts counts = new Counts();
        while (parser.nextToken() == JsonToken.PROPERTY_NAME) {
            String name = parser.currentName();
            JsonToken value = parser.nextToken();
            switch (name) {
                case "version" -> versionMatches = value == JsonToken.VALUE_NUMBER_INT
                    && parser.getNumberType() == JsonParser.NumberType.INT
                    && parser.getIntValue() == schemaVersion;
                case "items" -> counts.items = countArray(parser, value);
                case "archived" -> counts.archived = countArray(parser, value);
                default -> parser.skipChildren();
            }
        }
        if (parser.currentToken() != JsonToken.END_OBJECT || parser.nextToken() != null) {
            throw invalid();
        }

        // items 없음·배열 아님(-1), archived가 있는데 배열 아님(-1, 없으면 -2)은 틀림.
        if (!Boolean.TRUE.equals(versionMatches) || counts.items < 0 || counts.archived == -1) {
            throw invalid();
        }
        return counts;
    }

    // 배열이면 바로 아래 원소 수, 아니면 -1(값은 건너뜀).
    private static int countArray(JsonParser parser, JsonToken value) {
        if (value != JsonToken.START_ARRAY) {
            parser.skipChildren();
            return -1;
        }
        int count = 0;
        for (JsonToken token = parser.nextToken(); token != JsonToken.END_ARRAY; token = parser.nextToken()) {
            if (token == null) {
                throw invalid();
            }
            parser.skipChildren();
            count++;
        }
        return count;
    }

    private static final class Counts {
        private int items = -1;
        private int archived = -2;
    }

    private static BusinessException invalid() {
        return new BusinessException(ErrorCode.INVALID_SCHEDULE_BACKUP);
    }

    public record Result(int itemCount, int archivedCount, int sizeBytes) {
    }
}
