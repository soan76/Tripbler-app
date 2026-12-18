package com.tripbler.backend.assistant.engine;

import java.time.Duration;
import java.util.Map;

import com.tripbler.backend.assistant.dto.AssistantMessageResponse.Action;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse.ActionMessages;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse.TemplateMessage;
import com.tripbler.backend.assistant.memory.ConversationMemory.IssuedAction;
import com.tripbler.backend.assistant.memory.ServerIds;

/**
 * 앱 실행 지시를 만들고 실행 상태에 발급 기록을 남긴다. 지시는 검증된 값으로만 만들며 LLM 출력을 그대로 복사하지 않는다.
 * 1단계 지시는 actionsVersion 1이다.
 */
public final class AppActions {

    public static final int ACTIONS_VERSION = 1;
    public static final Duration EXPIRES_IN = Duration.ofSeconds(60);

    private AppActions() {
    }

    /** 앱이 실행한 뒤 성공·실패 문구를 보여 주는 주 지시(needs_app_action). */
    public static Action primary(
        TurnContext ctx, String type, Map<String, Object> data, String resultSetId,
        TemplateMessage succeeded, TemplateMessage failed
    ) {
        return issue(ctx, type, data, resultSetId, new ActionMessages(succeeded, failed));
    }

    /** completed에 붙는 보조 지시. 문구는 응답의 message가 맡는다. */
    public static Action supplemental(TurnContext ctx, String type, Map<String, Object> data) {
        return issue(ctx, type, data, null, null);
    }

    private static Action issue(
        TurnContext ctx, String type, Map<String, Object> data, String resultSetId, ActionMessages messages
    ) {
        String actionId = ServerIds.newId("a_");
        ctx.memory().issueAction(actionId, new IssuedAction(type, resultSetId, "issued"));
        return new Action(actionId, type, (int) EXPIRES_IN.toSeconds(), data, messages);
    }
}
