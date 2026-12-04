package com.tripbler.backend.schedule.controller;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.SocketTimeoutException;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import java.util.function.LongSupplier;
import java.util.regex.Pattern;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Validator;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.schedule.dto.ScheduleBackupCreateRequest;
import com.tripbler.backend.schedule.service.ScheduleBackupPolicy;

import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.node.JsonNodeType;

// 백업 만들기·여러 개 삭제 요청 본문을 크기 한도 안에서만 읽는다. 일반 @RequestBody는 JSON 본문 크기 상한이 없어
// 큰 본문을 모두 메모리에 올린 뒤에야 거절할 수 있으므로, 한도+1바이트까지만 읽고 넘으면 413으로 끊는다.
// 해석·검증 실패는 400 INVALID_SCHEDULE_BACKUP이며, 예외 메시지(원문 일부가 들어갈 수 있음)는 남기지 않는다.
// 본문은 만들기 자리를 쥔 채 읽으므로 읽기 전체에 시간 상한을 둔다. 조금씩 읽으며 시작 뒤 지난 시간을 확인해 넘으면
// 408 SCHEDULE_BACKUP_UPLOAD_TIMEOUT으로 끊는다(1바이트씩 느리게 보내 자리를 오래 쥐는 것을 막음).
// 한계: 확인은 읽기 한 번이 끝날 때마다 하므로, 데이터가 오지 않아 멈춘 읽기 하나는 Tomcat 소켓 읽기 시간 제한
// (server.tomcat.connection-timeout)까지 기다린다. 따라서 자리를 쥐는 최대 시간은 상한 + 읽기 한 번의 제한이다.
// 이 계산은 Content-Length 본문에서만 맞다. chunked 본문은 Tomcat이 chunk 머리(크기·확장·trailer)를 해석하는 동안
// read()가 돌아오지 않고, 그 사이 1바이트씩 오면 소켓 시간 제한도 계속 다시 시작돼 상한을 피한다. 그래서 길이를
// 알리지 않은 본문은 읽지 않고 411로 거절한다(Content-Length와 chunked가 함께 오면 Tomcat이 길이를 지워 -1이 됨).
@Component
public class ScheduleBackupRequestReader {

    // 한 번에 읽는 크기. 상한 확인 간격이 되며, 본문 버퍼가 한도보다 크게 자라지 않게 작게 둔다.
    private static final int CHUNK_BYTES = 8 * 1024;

    // UUID.fromString은 "1-1-1-1-1"처럼 짧은 형식도 받으므로 8-4-4-4-12 16진수 형식을 먼저 확인한다.
    private static final Pattern UUID_FORMAT =
        Pattern.compile("[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}");

    private final ObjectMapper objectMapper;
    private final Validator validator;
    private final long readTimeoutNanos;
    private final LongSupplier nanoTime;

    @Autowired
    public ScheduleBackupRequestReader(
        ObjectMapper objectMapper,
        Validator validator,
        @Value("${schedule-backup.create.body-read-timeout-ms:15000}") long readTimeoutMillis
    ) {
        this(objectMapper, validator, readTimeoutMillis, System::nanoTime);
    }

    // 테스트에서 시계를 바꿔 끼운다.
    ScheduleBackupRequestReader(
        ObjectMapper objectMapper,
        Validator validator,
        long readTimeoutMillis,
        LongSupplier nanoTime
    ) {
        this.objectMapper = objectMapper;
        this.validator = validator;
        this.readTimeoutNanos = TimeUnit.MILLISECONDS.toNanos(Math.max(1, readTimeoutMillis));
        this.nanoTime = nanoTime;
    }

    // 헤더만 보고 거절한다(본문을 읽지 않음). 컨트롤러가 자리를 잡기 전에 부른다.
    public void requireDeclaredLength(HttpServletRequest request) {
        if (request.getContentLengthLong() < 0) {
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_LENGTH_REQUIRED);
        }
    }

    public ScheduleBackupCreateRequest read(HttpServletRequest request) {
        requireDeclaredLength(request);
        long declared = request.getContentLengthLong();
        if (declared > ScheduleBackupPolicy.MAX_REQUEST_BODY_BYTES) {
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_TOO_LARGE);
        }

        byte[] body = readBody(request, ScheduleBackupPolicy.MAX_REQUEST_BODY_BYTES);

        ScheduleBackupCreateRequest parsed;
        try {
            parsed = objectMapper.readValue(body, ScheduleBackupCreateRequest.class);
        } catch (JacksonException exception) {
            throw new BusinessException(ErrorCode.INVALID_SCHEDULE_BACKUP);
        }

        if (parsed == null || !validator.validate(parsed).isEmpty() || !isValidLabel(parsed.label())) {
            throw new BusinessException(ErrorCode.INVALID_SCHEDULE_BACKUP);
        }
        return parsed;
    }

    // 여러 개 삭제 본문 {"backupIds":[...]}. 만들기와 같은 방식(길이 헤더 필수, 한도+1바이트, 시간 상한)으로 읽되
    // 한도는 MAX_DELETE_BODY_BYTES다. 배열, 1~MAX_BACKUPS개, 모두 UUID 형식 문자열, 중복 없음(UUID로 바꾼 뒤 비교해
    // 대소문자만 다른 것도 중복). 어기면 400 INVALID_SCHEDULE_BACKUP. 보낸 순서를 그대로 돌려준다.
    public List<UUID> readBackupIds(HttpServletRequest request) {
        requireDeclaredLength(request);
        if (request.getContentLengthLong() > ScheduleBackupPolicy.MAX_DELETE_BODY_BYTES) {
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_TOO_LARGE);
        }

        JsonNode ids;
        try {
            ids = objectMapper.readTree(readBody(request, ScheduleBackupPolicy.MAX_DELETE_BODY_BYTES))
                .get("backupIds");
        } catch (JacksonException exception) {
            throw new BusinessException(ErrorCode.INVALID_SCHEDULE_BACKUP);
        }
        if (ids == null || !ids.isArray() || ids.isEmpty() || ids.size() > ScheduleBackupPolicy.MAX_BACKUPS) {
            throw new BusinessException(ErrorCode.INVALID_SCHEDULE_BACKUP);
        }

        Set<UUID> parsed = new LinkedHashSet<>();
        for (JsonNode id : ids) {
            if (id.getNodeType() != JsonNodeType.STRING || !UUID_FORMAT.matcher(id.asString()).matches()
                || !parsed.add(UUID.fromString(id.asString()))) {
                throw new BusinessException(ErrorCode.INVALID_SCHEDULE_BACKUP);
            }
        }
        return List.copyOf(parsed);
    }

    // 기록 이름은 선택이다(없거나 null이면 통과). 있으면 공백만이 아니고 코드 포인트 1~60개.
    // 문자열이 아닌 값(숫자 등)은 역직렬화에서 이미 거절된다(ScheduleBackupCreateRequest.StrictString).
    private static boolean isValidLabel(String label) {
        if (label == null) {
            return true;
        }
        int length = label.codePointCount(0, label.length());
        return !label.isBlank() && length <= ScheduleBackupPolicy.MAX_LABEL_CODE_POINTS;
    }

    // 한도+1바이트까지, 시간 상한 안에서만 읽는다.
    private byte[] readBody(HttpServletRequest request, int maxBytes) {
        long startedAt = nanoTime.getAsLong();
        int limit = maxBytes + 1;
        ByteArrayOutputStream body = new ByteArrayOutputStream(CHUNK_BYTES);
        byte[] chunk = new byte[CHUNK_BYTES];
        try (InputStream input = request.getInputStream()) {
            while (body.size() < limit) {
                int read = input.read(chunk, 0, Math.min(chunk.length, limit - body.size()));
                if (read < 0) {
                    break;
                }
                body.write(chunk, 0, read);
                if (expired(startedAt)) {
                    throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_UPLOAD_TIMEOUT);
                }
            }
        } catch (SocketTimeoutException exception) {
            // Tomcat 소켓 읽기 시간 제한에 걸린 경우도 같은 뜻이다.
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_UPLOAD_TIMEOUT);
        } catch (IOException exception) {
            if (expired(startedAt)) {
                throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_UPLOAD_TIMEOUT);
            }
            throw new BusinessException(ErrorCode.INVALID_SCHEDULE_BACKUP);
        }
        if (body.size() > maxBytes) {
            throw new BusinessException(ErrorCode.SCHEDULE_BACKUP_TOO_LARGE);
        }
        return body.toByteArray();
    }

    private boolean expired(long startedAt) {
        return nanoTime.getAsLong() - startedAt > readTimeoutNanos;
    }
}
