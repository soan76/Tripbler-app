package com.tripbler.backend.assistant.memory;

import java.time.Instant;
import java.util.concurrent.CompletableFuture;

import com.tripbler.backend.assistant.dto.AssistantMessageResponse;

/**
 * 대화 하나. 사용자 ID에 묶여 있고, 모든 필드는 이 객체의 잠금(synchronized) 안에서만 읽고 쓴다.
 *
 * <p>처리 중인 턴은 하나다. 새 요청이 오면 이전 턴은 대체되고, 그 턴의 늦은 결과는 기억에 쓰지 않는다.
 */
public final class ConversationState {

    /** 처리 중인 턴. 응답 future를 먼저 끝낸 쪽(처리 완료, 취소, 대체, 시간 초과)의 응답이 앱에 간다. */
    public record InFlightTurn(String requestId, long turnSeq, CompletableFuture<AssistantMessageResponse> response) {
    }

    private final String id;
    private final String userId;
    private long turnSeq;
    private Instant lastActiveAt;
    private ConversationMemory memory = new ConversationMemory();
    private InFlightTurn inFlight;

    ConversationState(String id, String userId, Instant now) {
        this.id = id;
        this.userId = userId;
        this.lastActiveAt = now;
    }

    public String id() {
        return id;
    }

    public String userId() {
        return userId;
    }

    public synchronized long turnSeq() {
        return turnSeq;
    }

    public synchronized long nextTurnSeq() {
        return ++turnSeq;
    }

    public synchronized Instant lastActiveAt() {
        return lastActiveAt;
    }

    public synchronized void touch(Instant now) {
        lastActiveAt = now;
    }

    public synchronized ConversationMemory memory() {
        return memory;
    }

    public synchronized void replaceMemory(ConversationMemory memory) {
        this.memory = memory;
    }

    public synchronized InFlightTurn inFlight() {
        return inFlight;
    }

    public synchronized void setInFlight(InFlightTurn inFlight) {
        this.inFlight = inFlight;
    }

    /** 이 턴이 아직 처리 중인 턴인지. */
    public synchronized boolean isCurrent(InFlightTurn turn) {
        return inFlight == turn;
    }
}
