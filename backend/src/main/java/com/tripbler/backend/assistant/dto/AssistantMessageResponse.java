package com.tripbler.backend.assistant.dto;

import java.util.List;
import java.util.Map;

import com.fasterxml.jackson.annotation.JsonInclude;

/**
 * 집사 메시지 응답. 계약: docs/assistant-api/messages.md 3절.
 *
 * <p>모든 필드는 항상 있고, 값이 없으면 null(목록은 [])이다.
 */
@JsonInclude(JsonInclude.Include.ALWAYS)
public record AssistantMessageResponse(
    String requestId,
    String conversationId,
    Long turnSeq,
    int actionsVersion,
    String status,
    String errorCode,
    Long retryAfterSeconds,
    TemplateMessage message,
    List<Action> actions,
    Pending pending
) {

    /** 앱이 한국어 문구를 고르는 템플릿 ID와 값. 값은 도구 결과에서만 채운다. */
    @JsonInclude(JsonInclude.Include.ALWAYS)
    public record TemplateMessage(String templateId, Map<String, Object> values) {
    }

    @JsonInclude(JsonInclude.Include.ALWAYS)
    public record Action(
        String actionId,
        String type,
        int expiresInSeconds,
        Map<String, Object> data,
        ActionMessages messages
    ) {
    }

    @JsonInclude(JsonInclude.Include.ALWAYS)
    public record ActionMessages(TemplateMessage succeeded, TemplateMessage failed) {
    }

    @JsonInclude(JsonInclude.Include.ALWAYS)
    public record Pending(
        String pendingId,
        String kind,
        TemplateMessage question,
        List<Choice> choices,
        int expiresInSeconds
    ) {
    }

    @JsonInclude(JsonInclude.Include.ALWAYS)
    public record Choice(String choiceId, TemplateMessage label) {
    }
}
