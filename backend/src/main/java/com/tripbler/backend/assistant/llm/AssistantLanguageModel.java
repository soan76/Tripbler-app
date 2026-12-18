package com.tripbler.backend.assistant.llm;

import java.util.List;
import java.util.Map;

/**
 * 집사가 쓰는 LLM. 테스트에서는 가짜 구현으로 바꾼다.
 *
 * <p>요청 하나에 부르는 횟수는 {@code LlmBudget}이 센다. 구현체는 재시도하지 않는다.
 */
public interface AssistantLanguageModel {

    /** 키가 있어 부를 수 있는지. 없으면 집사 API는 503이다. */
    boolean available();

    /** 로그에 남길 모델 ID. */
    String modelId();

    /**
     * @return 모델이 만든 글자(구조화된 출력이면 JSON 글자)
     * @throws AssistantModelException 호출 실패, 시간 초과, 제공자 한도, 끝까지 만들지 못한 응답
     */
    String complete(LlmRequest request);

    /** 대화 기록의 한 줄. role은 user 또는 assistant. */
    record Turn(String role, String text) {
    }

    /**
     * @param systemPrompt 규칙. 사용자 데이터를 넣지 않는다.
     * @param history 최근 대화(오래된 순)
     * @param userMessage 이번 요청
     * @param jsonSchema 구조화된 출력 형식. 일반 글이면 null
     * @param maxOutputTokens 출력 토큰 상한
     */
    record LlmRequest(
        String systemPrompt,
        List<Turn> history,
        String userMessage,
        Map<String, Object> jsonSchema,
        int maxOutputTokens
    ) {
        public LlmRequest {
            history = List.copyOf(history);
        }
    }
}
