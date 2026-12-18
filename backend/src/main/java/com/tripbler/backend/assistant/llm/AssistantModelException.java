package com.tripbler.backend.assistant.llm;

/** 집사 LLM 호출이 실패했다(장애, 시간 초과, 제공자 한도, 끝까지 만들지 못한 응답). 메시지에 요청 글자를 넣지 않는다. */
public class AssistantModelException extends RuntimeException {

    public AssistantModelException(String reason) {
        super(reason);
    }
}
