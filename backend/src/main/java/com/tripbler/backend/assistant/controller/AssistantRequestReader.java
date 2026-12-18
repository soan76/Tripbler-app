package com.tripbler.backend.assistant.controller;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;

import org.springframework.stereotype.Component;

import com.tripbler.backend.assistant.dto.AssistantMessageRequest;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Validator;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.ObjectMapper;

/**
 * 메시지 요청 본문을 16KB 안에서만 읽는다. 일반 @RequestBody는 크기 상한이 없어, 한도+1바이트까지만 읽고 넘으면 413으로 끊는다.
 * 해석·검증 실패는 400이며 예외 메시지(본문 일부가 들어갈 수 있음)는 남기지 않는다.
 * 재전송 비교를 위해 원문 대신 본문의 SHA-256 해시를 함께 돌려준다.
 */
@Component
public class AssistantRequestReader {

    public static final int MAX_BODY_BYTES = 16 * 1024;

    /** 읽은 요청과 본문 해시. */
    public record ReadRequest(AssistantMessageRequest request, String bodyHash) {
    }

    private final ObjectMapper objectMapper;
    private final Validator validator;

    public AssistantRequestReader(ObjectMapper objectMapper, Validator validator) {
        this.objectMapper = objectMapper;
        this.validator = validator;
    }

    public ReadRequest read(HttpServletRequest request) {
        if (request.getContentLengthLong() > MAX_BODY_BYTES) {
            throw new BusinessException(ErrorCode.PAYLOAD_TOO_LARGE);
        }
        byte[] body = readLimited(request);

        AssistantMessageRequest parsed;
        try {
            parsed = objectMapper.readValue(body, AssistantMessageRequest.class);
        } catch (JacksonException exception) {
            throw new BusinessException(ErrorCode.INVALID_REQUEST, "요청 본문 형식이 올바르지 않습니다.");
        }
        if (parsed == null || !validator.validate(parsed).isEmpty()) {
            throw new BusinessException(ErrorCode.INVALID_REQUEST);
        }
        return new ReadRequest(parsed, sha256(body));
    }

    private static byte[] readLimited(HttpServletRequest request) {
        try (InputStream input = request.getInputStream()) {
            ByteArrayOutputStream buffer = new ByteArrayOutputStream();
            byte[] chunk = new byte[4096];
            int read;
            while ((read = input.read(chunk)) != -1) {
                if (buffer.size() + read > MAX_BODY_BYTES) {
                    throw new BusinessException(ErrorCode.PAYLOAD_TOO_LARGE);
                }
                buffer.write(chunk, 0, read);
            }
            return buffer.toByteArray();
        } catch (IOException exception) {
            throw new BusinessException(ErrorCode.INVALID_REQUEST, "요청 본문을 읽지 못했습니다.");
        }
    }

    private static String sha256(byte[] body) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(body));
        } catch (NoSuchAlgorithmException exception) {
            throw new IllegalStateException(exception);
        }
    }
}
