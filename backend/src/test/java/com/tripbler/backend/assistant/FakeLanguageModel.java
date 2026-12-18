package com.tripbler.backend.assistant;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.List;
import java.util.function.Function;

import com.tripbler.backend.assistant.llm.AssistantLanguageModel;
import com.tripbler.backend.assistant.llm.AssistantModelException;

/**
 * 가짜 집사 LLM. 정해 둔 출력을 차례로 돌려주고, 받은 요청을 기록한다(호출 횟수·프롬프트 확인용).
 * 정상 출력뿐 아니라 깨진 JSON, 모르는 의도, 호출 실패도 낼 수 있다.
 */
public final class FakeLanguageModel implements AssistantLanguageModel {

    /** 출력 대신 호출 실패를 내는 표시. */
    public static final String FAIL = "__FAIL__";

    private final Deque<Object> outputs = new ArrayDeque<>();
    private final List<LlmRequest> requests = new ArrayList<>();
    private boolean available = true;

    public FakeLanguageModel reply(String... jsonOrText) {
        outputs.addAll(List.of(jsonOrText));
        return this;
    }

    /** 요청을 보고 출력을 정한다(지연·차단 테스트용). */
    public FakeLanguageModel replyWith(Function<LlmRequest, String> responder) {
        outputs.add(responder);
        return this;
    }

    public void setAvailable(boolean available) {
        this.available = available;
    }

    public synchronized List<LlmRequest> requests() {
        return List.copyOf(requests);
    }

    public synchronized int calls() {
        return requests.size();
    }

    @Override
    public boolean available() {
        return available;
    }

    @Override
    public String modelId() {
        return "fake-model";
    }

    @Override
    @SuppressWarnings("unchecked")
    public String complete(LlmRequest request) {
        Object next;
        synchronized (this) {
            requests.add(request);
            next = outputs.poll();
        }
        if (next == null) {
            throw new AssistantModelException("no-fake-output");
        }
        String output = next instanceof Function<?, ?> responder
            ? ((Function<LlmRequest, String>) responder).apply(request)
            : (String) next;
        if (FAIL.equals(output)) {
            throw new AssistantModelException("fake-failure");
        }
        return output;
    }

    /** 해석 출력 JSON을 만든다: 의도 하나와 slots(JSON 객체 글자). */
    public static String intent(String intent, String slotsJson) {
        return "{\"intents\":[{\"intent\":\"" + intent + "\",\"confidence\":\"high\",\"slots\":" + slotsJson + "}]}";
    }
}
