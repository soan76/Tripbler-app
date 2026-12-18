package com.tripbler.backend.assistant.memory;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Comparator;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.function.Supplier;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;

/**
 * 대화 보관소(서버 메모리). 마지막 요청 뒤 30분이 지나거나 서버가 다시 시작되면 대화가 사라진다.
 *
 * <p>개수 상한에 닿으면 만료된 대화를 지우고, 그래도 가득이면 가장 오래 쉰 대화를 지운다(그 사용자는 다음 요청에서
 * 대화 없음 404를 받고 새 대화로 이어 간다). 다른 사용자의 대화는 없는 대화와 같게 다룬다.
 */
@Component
public class ConversationStore {

    public static final Duration IDLE_TTL = Duration.ofMinutes(30);
    static final int DEFAULT_CAPACITY = 10_000;

    private static final Logger log = LoggerFactory.getLogger(ConversationStore.class);

    private final Map<String, ConversationState> conversations = new ConcurrentHashMap<>();
    private final Clock clock;
    private final int capacity;
    private final Supplier<String> idGenerator;

    @Autowired
    public ConversationStore() {
        this(Clock.systemUTC(), DEFAULT_CAPACITY, () -> ServerIds.newId("c_"));
    }

    public ConversationStore(Clock clock, int capacity, Supplier<String> idGenerator) {
        this.clock = clock;
        this.capacity = capacity;
        this.idGenerator = idGenerator;
    }

    public synchronized ConversationState create(String userId) {
        Instant now = clock.instant();
        if (conversations.size() >= capacity) {
            removeExpired(now);
        }
        if (conversations.size() >= capacity) {
            conversations.values().stream()
                .min(Comparator.comparing(ConversationState::lastActiveAt))
                .ifPresent(oldest -> conversations.remove(oldest.id()));
            log.warn("집사 대화 보관 상한 도달: capacity={}", capacity);
        }
        ConversationState state = new ConversationState(idGenerator.get(), userId, now);
        conversations.put(state.id(), state);
        return state;
    }

    /** 내 대화이고 만료되지 않았으면 돌려준다. 만료된 대화는 이때 지운다. */
    public Optional<ConversationState> find(String userId, String conversationId) {
        if (conversationId == null) {
            return Optional.empty();
        }
        ConversationState state = conversations.get(conversationId);
        if (state == null || !state.userId().equals(userId)) {
            return Optional.empty();
        }
        if (isExpired(state, clock.instant())) {
            conversations.remove(conversationId, state);
            return Optional.empty();
        }
        return Optional.of(state);
    }

    /** 내 대화면 지우고 돌려준다. 없거나 다른 사용자의 대화면 아무것도 하지 않는다. */
    public Optional<ConversationState> remove(String userId, String conversationId) {
        ConversationState state = conversations.get(conversationId);
        if (state == null || !state.userId().equals(userId)) {
            return Optional.empty();
        }
        conversations.remove(conversationId, state);
        return Optional.of(state);
    }

    public int size() {
        return conversations.size();
    }

    private void removeExpired(Instant now) {
        conversations.values().removeIf(state -> isExpired(state, now));
    }

    private static boolean isExpired(ConversationState state, Instant now) {
        return !now.isBefore(state.lastActiveAt().plus(IDLE_TTL));
    }
}
