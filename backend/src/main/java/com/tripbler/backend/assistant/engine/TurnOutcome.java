package com.tripbler.backend.assistant.engine;

import java.util.List;

import com.tripbler.backend.assistant.dto.AssistantMessageResponse.Action;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse.Pending;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse.TemplateMessage;

/**
 * 턴 처리 결과(응답 본문의 status 이하 부분). 상태별 모양은 계약 3절 표를 따른다.
 */
public record TurnOutcome(
    String status,
    String errorCode,
    Long retryAfterSeconds,
    TemplateMessage message,
    List<Action> actions,
    Pending pending
) {

    public static final String COMPLETED = "completed";
    public static final String NEEDS_APP_ACTION = "needs_app_action";
    public static final String NEEDS_INPUT = "needs_input";
    public static final String UNSUPPORTED = "unsupported";
    public static final String FAILED = "failed";
    public static final String CANCELLED = "cancelled";

    public TurnOutcome {
        actions = List.copyOf(actions);
    }

    public static TurnOutcome completed(TemplateMessage message) {
        return new TurnOutcome(COMPLETED, null, null, message, List.of(), null);
    }

    public static TurnOutcome completed(TemplateMessage message, Action supplementalAction) {
        return new TurnOutcome(COMPLETED, null, null, message, List.of(supplementalAction), null);
    }

    public static TurnOutcome needsAppAction(Action action) {
        return new TurnOutcome(NEEDS_APP_ACTION, null, null, null, List.of(action), null);
    }

    public static TurnOutcome needsInput(Pending pending) {
        return new TurnOutcome(NEEDS_INPUT, null, null, null, List.of(), pending);
    }

    public static TurnOutcome unsupported(TemplateMessage message) {
        return new TurnOutcome(UNSUPPORTED, null, null, message, List.of(), null);
    }

    public static TurnOutcome failed(String errorCode) {
        return failed(errorCode, null);
    }

    public static TurnOutcome failed(String errorCode, Long retryAfterSeconds) {
        return new TurnOutcome(FAILED, errorCode, retryAfterSeconds, Templates.error(errorCode), List.of(), null);
    }

    public static TurnOutcome cancelled(String errorCode) {
        return new TurnOutcome(CANCELLED, errorCode, null, null, List.of(), null);
    }

    /** 결과 안내 뒤 이어서 물을 질문(continue)을 붙인다. failed·cancelled에는 붙이지 않는다. */
    public TurnOutcome withPending(Pending continuation) {
        return new TurnOutcome(status, errorCode, retryAfterSeconds, message, actions, continuation);
    }

    /** 대화 기록에 남길 집사 쪽 요약. */
    public String historyText() {
        if (message != null) {
            return Templates.historySummary(message);
        }
        if (!actions.isEmpty() && actions.get(0).messages() != null) {
            return Templates.historySummary(actions.get(0).messages().succeeded());
        }
        if (pending != null) {
            return Templates.historySummary(pending.question());
        }
        return "[" + status + "]";
    }
}
