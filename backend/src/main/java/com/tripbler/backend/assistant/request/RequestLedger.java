package com.tripbler.backend.assistant.request;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.util.Comparator;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;

import com.tripbler.backend.assistant.dto.AssistantMessageResponse;

/**
 * (사용자, requestId)별 응답 기록. 같은 요청이 다시 오면 실행하지 않고 같은 응답을 준다(처리 중이면 끝날 때까지 기다림).
 * 본문이 다르면 원문 대신 본문 해시로 알아낸다. 취소가 요청보다 먼저 온 경우도 10분 동안 기억한다.
 *
 * <p>개수 상한에 닿으면 만료된 기록을 지우고, 그래도 가득이면 끝난 기록 중 가장 오래된 것을 지운다.
 * 끝나지 않은 기록만으로 가득하면 새 요청을 받지 않는다(동시 처리 상한이 있어 실제로는 생기지 않음).
 */
@Component
public class RequestLedger {

    public static final Duration RETENTION = Duration.ofMinutes(10);
    static final int DEFAULT_CAPACITY = 20_000;

    private static final Logger log = LoggerFactory.getLogger(RequestLedger.class);

    /** 한 요청의 기록. cancelRequested는 처리를 시작하기 전에 도착한 취소다. */
    public static final class Entry {
        private final String bodyHash;
        private final Instant createdAt;
        private final CompletableFuture<AssistantMessageResponse> response = new CompletableFuture<>();
        private volatile String conversationId;
        private volatile boolean cancelRequested;

        Entry(String bodyHash, Instant createdAt) {
            this.bodyHash = bodyHash;
            this.createdAt = createdAt;
        }

        public CompletableFuture<AssistantMessageResponse> response() {
            return response;
        }

        public String conversationId() {
            return conversationId;
        }

        public void setConversationId(String conversationId) {
            this.conversationId = conversationId;
        }

        public boolean cancelRequested() {
            return cancelRequested;
        }

        void requestCancel() {
            cancelRequested = true;
        }
    }

    /** begin 결과: 새 요청이면 fresh, 이미 받은 요청이면 그 기록, 해시가 다르면 conflict. */
    public record Begin(Entry entry, boolean fresh, boolean conflict, boolean cancelledBeforeArrival) {
    }

    private record Key(String userId, String requestId) {
    }

    private final Map<Key, Entry> entries = new LinkedHashMap<>();
    private final Map<Key, Instant> earlyCancels = new LinkedHashMap<>();
    private final Clock clock;
    private final int capacity;

    @Autowired
    public RequestLedger() {
        this(Clock.systemUTC(), DEFAULT_CAPACITY);
    }

    public RequestLedger(Clock clock, int capacity) {
        this.clock = clock;
        this.capacity = capacity;
    }

    public synchronized Begin begin(String userId, String requestId, String bodyHash) {
        Instant now = clock.instant();
        Key key = new Key(userId, requestId);
        Entry existing = entries.get(key);
        if (existing != null && !isExpired(existing.createdAt, now)) {
            return new Begin(existing, false, !existing.bodyHash.equals(bodyHash), false);
        }

        if (existing != null) {
            entries.remove(key); // 만료된 같은 키는 지우고 새로 넣어 넣은 순서(=시각 순서)를 지킨다.
        }
        pruneExpired(now);
        makeRoom(now);
        Entry entry = new Entry(bodyHash, now);
        entries.put(key, entry);

        Instant cancelledAt = earlyCancels.remove(key);
        boolean cancelled = cancelledAt != null && !isExpired(cancelledAt, now);
        return new Begin(entry, true, false, cancelled);
    }

    /** 요청을 받지 못한 경우(400·404·429 등) 기록을 지워, 같은 requestId로 다시 보낼 수 있게 한다. */
    public synchronized void forget(String userId, String requestId, Entry entry) {
        entries.remove(new Key(userId, requestId), entry);
    }

    /**
     * 취소 요청. 기록이 있으면 그 기록을 돌려주고(취소 표시), 없으면 먼저 온 취소로 기억한다.
     */
    public synchronized Entry cancel(String userId, String requestId) {
        Instant now = clock.instant();
        Key key = new Key(userId, requestId);
        Entry entry = entries.get(key);
        if (entry != null && !isExpired(entry.createdAt, now)) {
            entry.requestCancel();
            return entry;
        }
        if (earlyCancels.size() >= capacity) {
            earlyCancels.values().removeIf(at -> isExpired(at, now));
        }
        earlyCancels.remove(key); // 다시 넣어 시각 순서를 지킨다.
        if (earlyCancels.size() < capacity) {
            earlyCancels.put(key, now);
        }
        return null;
    }

    public synchronized int size() {
        return entries.size();
    }

    /** 넣은 순서가 시각 순서이므로 앞에서부터 만료된 기록만 지운다(만료되지 않은 기록을 만나면 멈춤). */
    private void pruneExpired(Instant now) {
        Iterator<Entry> entryIterator = entries.values().iterator();
        while (entryIterator.hasNext() && isExpired(entryIterator.next().createdAt, now)) {
            entryIterator.remove();
        }
        Iterator<Instant> cancelIterator = earlyCancels.values().iterator();
        while (cancelIterator.hasNext() && isExpired(cancelIterator.next(), now)) {
            cancelIterator.remove();
        }
    }

    private void makeRoom(Instant now) {
        if (entries.size() < capacity) {
            return;
        }
        entries.values().removeIf(entry -> isExpired(entry.createdAt, now));
        if (entries.size() < capacity) {
            return;
        }
        entries.entrySet().stream()
            .filter(item -> item.getValue().response.isDone())
            .min(Comparator.comparing(item -> item.getValue().createdAt))
            .map(Map.Entry::getKey)
            .ifPresentOrElse(entries::remove, () -> {
                log.warn("집사 요청 기록 상한 도달: capacity={}", capacity);
                throw new LedgerFullException();
            });
    }

    private static boolean isExpired(Instant createdAt, Instant now) {
        return !now.isBefore(createdAt.plus(RETENTION));
    }

    /** 끝나지 않은 기록만으로 가득 찼다. 서비스가 429로 바꾼다. */
    public static final class LedgerFullException extends RuntimeException {
        public LedgerFullException() {
            super("ledger-full");
        }
    }
}
