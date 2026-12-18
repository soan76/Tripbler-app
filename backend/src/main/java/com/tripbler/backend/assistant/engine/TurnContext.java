package com.tripbler.backend.assistant.engine;

import java.time.Instant;
import java.util.List;
import java.util.Locale;
import java.util.function.BooleanSupplier;

import com.tripbler.backend.assistant.dto.AssistantMessageRequest;
import com.tripbler.backend.assistant.llm.LlmBudget;
import com.tripbler.backend.assistant.memory.ConversationMemory;
import com.tripbler.backend.assistant.memory.PendingAction;

/**
 * 턴 하나를 처리하는 동안의 값. memory는 이 턴의 복사본이며, 턴이 유효하게 끝날 때만 대화에 반영된다.
 *
 * @param answering 이번 입력이 답하는 대기 작업(되묻기 횟수 계산용). 새 요청이면 null
 * @param active 이 턴이 아직 유효한지(취소·대체·시간 초과면 false). 도구를 부르기 전에 확인한다.
 */
public record TurnContext(
    String userId,
    String clientIp,
    AssistantMessageRequest.Context appContext,
    ConversationMemory memory,
    LlmBudget budget,
    Instant now,
    PendingAction answering,
    BooleanSupplier active
) {

    public TurnContext withAnswering(PendingAction pending) {
        return new TurnContext(userId, clientIp, appContext, memory, budget, now, pending, active);
    }

    /** 취소·대체된 턴이면 남은 단계(외부 호출)를 실행하지 않는다. */
    public void ensureActive() {
        if (!active.getAsBoolean()) {
            throw new TurnAbandonedException();
        }
    }

    /** 턴이 취소·대체·시간 초과로 끝나 더 진행하지 않는다. 응답은 이미 다른 쪽이 정했다. */
    public static final class TurnAbandonedException extends RuntimeException {
        public TurnAbandonedException() {
            super("turn-abandoned");
        }
    }

    public String preferredCurrency() {
        String currency = appContext.preferredCurrency();
        return currency == null ? "KRW" : currency.toUpperCase(Locale.ROOT);
    }

    public List<String> travelCountries() {
        return appContext.travelCountries() == null ? List.of() : appContext.travelCountries();
    }

    /** 앱이 보낸 화면의 장소 목록(보이는 순서). */
    public List<String> screenPlaceIds() {
        var map = appContext.map();
        return map == null || map.placeIds() == null ? List.of() : map.placeIds();
    }

    public String screenSelectedPlaceId() {
        var map = appContext.map();
        return map == null ? null : map.selectedPlaceId();
    }
}
