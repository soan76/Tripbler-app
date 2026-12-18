package com.tripbler.backend.assistant.controller;

import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.tripbler.backend.assistant.dto.AssistantMessageRequest;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse;
import com.tripbler.backend.assistant.service.AssistantService;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;

import jakarta.servlet.http.HttpServletRequest;

/**
 * AI 집사 1단계 API. 모두 로그인이 필요하다(SecurityConfig). 사용자는 JWT sub로만 정하고 본문으로 받지 않는다.
 * 계약: docs/assistant-api.md
 */
@RestController
@RequestMapping("/api/v1/assistant")
public class AssistantController {

    private final AssistantService assistantService;
    private final AssistantRequestReader requestReader;

    public AssistantController(AssistantService assistantService, AssistantRequestReader requestReader) {
        this.assistantService = assistantService;
        this.requestReader = requestReader;
    }

    @PostMapping(path = "/messages", produces = "application/json;charset=UTF-8")
    public AssistantMessageResponse message(@AuthenticationPrincipal Jwt jwt, HttpServletRequest httpRequest) {
        AssistantRequestReader.ReadRequest read = requestReader.read(httpRequest);
        // IP는 번역 도구의 IP별 한도 키로만 쓴다(다른 API와 같이 접속 주소).
        return assistantService.handleMessage(jwt.getSubject(), httpRequest.getRemoteAddr(), read.request(),
            read.bodyHash());
    }

    @PostMapping("/requests/{requestId}/cancel")
    public ResponseEntity<Void> cancel(@AuthenticationPrincipal Jwt jwt, @PathVariable String requestId) {
        if (!requestId.matches(AssistantMessageRequest.UUID_PATTERN)) {
            throw new BusinessException(ErrorCode.INVALID_REQUEST);
        }
        assistantService.cancel(jwt.getSubject(), requestId);
        return ResponseEntity.noContent().build();
    }

    @DeleteMapping("/conversations/{conversationId}")
    public ResponseEntity<Void> delete(@AuthenticationPrincipal Jwt jwt, @PathVariable String conversationId) {
        if (!conversationId.matches(AssistantMessageRequest.SERVER_ID_PATTERN)) {
            throw new BusinessException(ErrorCode.INVALID_REQUEST);
        }
        assistantService.deleteConversation(jwt.getSubject(), conversationId);
        return ResponseEntity.noContent().build();
    }
}
