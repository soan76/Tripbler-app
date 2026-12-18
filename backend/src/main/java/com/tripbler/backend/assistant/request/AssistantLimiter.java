package com.tripbler.backend.assistant.request;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Component;

import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.common.ratelimit.RateLimitBucket;

/**
 * 집사 호출 한도(사용자 1분 10번, 문장 입력 사용자 하루 50번·전체 하루 1,000번)와 동시 처리 상한(사용자 2개, 전체 8개),
 * 처리 중인 같은 요청을 기다리는 재전송 상한(사용자 2개).
 * 넘으면 TooManyRequestsException(429, Retry-After)이다. 기록은 서버 메모리라 재시작하면 초기화된다.
 */
@Component
public class AssistantLimiter {

    static final int MAX_CONCURRENT_PER_USER = 2;
    static final int MAX_CONCURRENT_TOTAL = 8;
    // 재전송 대기는 최대 25초 요청 스레드를 쥔다. 처리 중인 요청이 사용자 2개뿐이므로 대기도 2개면 충분하다.
    static final int MAX_DUPLICATE_WAITS_PER_USER = 2;
    // 동시 처리는 요청 하나의 상한(20초) 안에 풀리므로 짧게 기다리게 한다.
    static final long CONCURRENCY_RETRY_AFTER_SECONDS = 5;

    private static final String GLOBAL_KEY = "*";

    private final AuthRateLimiter rateLimiter;
    private final int maxPerUser;
    private final int maxTotal;
    private final Map<String, Integer> running = new HashMap<>();
    private final Map<String, Integer> duplicateWaits = new HashMap<>();
    private int runningTotal;

    @Autowired
    public AssistantLimiter(AuthRateLimiter rateLimiter) {
        this(rateLimiter, MAX_CONCURRENT_PER_USER, MAX_CONCURRENT_TOTAL);
    }

    AssistantLimiter(AuthRateLimiter rateLimiter, int maxPerUser, int maxTotal) {
        this.rateLimiter = rateLimiter;
        this.maxPerUser = maxPerUser;
        this.maxTotal = maxTotal;
    }

    /** 호출 한도를 센다. text가 아니면 1분 한도만 센다. */
    public void acquireRate(String userId, boolean textInput) {
        if (textInput) {
            rateLimiter.acquireKeys(List.of(
                new AuthRateLimiter.Key(RateLimitBucket.ASSISTANT_USER_MINUTE, userId),
                new AuthRateLimiter.Key(RateLimitBucket.ASSISTANT_TEXT_USER_DAY, userId),
                new AuthRateLimiter.Key(RateLimitBucket.ASSISTANT_TEXT_GLOBAL_DAY, GLOBAL_KEY)));
        } else {
            rateLimiter.acquire(RateLimitBucket.ASSISTANT_USER_MINUTE, userId);
        }
    }

    /** 동시 처리 자리를 잡는다. 끝나면 반드시 {@link #release}를 부른다. */
    public synchronized void acquireSlot(String userId) {
        int mine = running.getOrDefault(userId, 0);
        if (mine >= maxPerUser || runningTotal >= maxTotal) {
            throw new TooManyRequestsException(CONCURRENCY_RETRY_AFTER_SECONDS);
        }
        running.put(userId, mine + 1);
        runningTotal++;
    }

    /** 처리 중인 같은 요청을 기다릴 자리를 잡는다. 끝나면 반드시 {@link #releaseDuplicateWait}를 부른다. */
    public synchronized void acquireDuplicateWait(String userId) {
        int mine = duplicateWaits.getOrDefault(userId, 0);
        if (mine >= MAX_DUPLICATE_WAITS_PER_USER) {
            throw new TooManyRequestsException(CONCURRENCY_RETRY_AFTER_SECONDS);
        }
        duplicateWaits.put(userId, mine + 1);
    }

    public synchronized void releaseDuplicateWait(String userId) {
        int mine = duplicateWaits.getOrDefault(userId, 0);
        if (mine <= 1) {
            duplicateWaits.remove(userId);
        } else {
            duplicateWaits.put(userId, mine - 1);
        }
    }

    public synchronized void release(String userId) {
        int mine = running.getOrDefault(userId, 0);
        if (mine <= 1) {
            running.remove(userId);
        } else {
            running.put(userId, mine - 1);
        }
        if (mine > 0) {
            runningTotal--;
        }
    }
}
