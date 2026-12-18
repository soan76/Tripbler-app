package com.tripbler.backend.assistant.memory;

import java.time.Instant;
import java.util.List;

import com.tripbler.backend.assistant.dto.AssistantMessageResponse.TemplateMessage;
import com.tripbler.backend.assistant.interpret.Interpretation.IntentCall;

/**
 * 실행 대기 작업(되묻기, 선택지, 이어서 할 작업, 위치 요청). 대화마다 하나이며 pendingId는 한 번만 쓴다.
 *
 * @param call 답을 받으면 실행할 의도와 지금까지 받은 매개변수
 * @param askedSlot 묻고 있는 매개변수 이름(clarification·choice). 없으면 null
 * @param askCount 같은 항목을 물어본 횟수
 * @param next 복합 요청에서 이 질문이 끝난 뒤 이어서 할지 물을 다음 의도. 없으면 null
 */
public record PendingAction(
    String pendingId,
    Kind kind,
    IntentCall call,
    String askedSlot,
    int askCount,
    TemplateMessage question,
    List<Choice> choices,
    Instant expiresAt,
    IntentCall next
) {

    public PendingAction {
        choices = List.copyOf(choices);
    }

    public enum Kind {
        CLARIFICATION("clarification"),
        CHOICE("choice"),
        CONTINUE("continue"),
        LOCATION("location");

        private final String id;

        Kind(String id) {
            this.id = id;
        }

        public String id() {
            return id;
        }
    }

    /**
     * 선택지. value는 kind에 따라 통화 코드, 장소 ID, accept·decline이다.
     * 장소 ID는 서버가 결과 목록에서 넣은 값이라 LLM이 만든 값이 아니다.
     */
    public record Choice(String choiceId, ChoiceKind kind, String value, TemplateMessage label) {
    }

    public enum ChoiceKind { CURRENCY, PLACE, ACCEPT, DECLINE }

    public PendingAction withNext(IntentCall next) {
        return new PendingAction(pendingId, kind, call, askedSlot, askCount, question, choices, expiresAt, next);
    }

    public boolean expired(Instant now) {
        return !now.isBefore(expiresAt);
    }

    /** 해석 프롬프트에 넣을 질문 설명. 매개변수 이름과 의도만 담는다(값, 장소 이름 없음). */
    public String describeForModel() {
        String intent = call == null ? "unknown" : call.intent().id();
        return switch (kind) {
            case CLARIFICATION, CHOICE -> "asking for \"" + (askedSlot == null ? "rephrase" : askedSlot)
                + "\" of intent " + intent;
            case CONTINUE -> "asking whether to continue with intent " + intent + " (yes/no)";
            case LOCATION -> "asking for the area to search for intent " + intent + " (slot region)";
        };
    }
}
