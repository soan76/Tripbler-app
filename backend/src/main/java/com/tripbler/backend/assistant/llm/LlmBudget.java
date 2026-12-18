package com.tripbler.backend.assistant.llm;

/**
 * 요청 하나의 집사 LLM 호출 횟수(해석, 출력 오류 재요청, 답변을 합쳐 3회). 번역 서비스의 AI 호출은 세지 않는다.
 * 한 요청은 한 스레드에서 처리하므로 동기화하지 않는다.
 */
public final class LlmBudget {

    public static final int MAX_CALLS_PER_REQUEST = 3;

    private final AssistantLanguageModel model;
    private final Runnable beforeCall;
    private int used;

    public LlmBudget(AssistantLanguageModel model) {
        this(model, () -> { });
    }

    /**
     * @param beforeCall 호출마다 먼저 실행한다. 취소·대체·시간 초과된 턴이면 예외를 던져 LLM을 부르지 않게 한다
     *     (해석, 형식 오류 재요청, 답변 작성 모두).
     */
    public LlmBudget(AssistantLanguageModel model, Runnable beforeCall) {
        this.model = model;
        this.beforeCall = beforeCall;
    }

    public boolean hasRemaining() {
        return used < MAX_CALLS_PER_REQUEST;
    }

    public int used() {
        return used;
    }

    /** @throws AssistantModelException 호출 실패이거나 남은 횟수가 없을 때 */
    public String complete(AssistantLanguageModel.LlmRequest request) {
        if (!hasRemaining()) {
            throw new AssistantModelException("budget");
        }
        beforeCall.run();
        used++;
        return model.complete(request);
    }
}
