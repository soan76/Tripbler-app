package com.tripbler.backend.assistant.service;

import java.time.Clock;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.SynchronousQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.BooleanSupplier;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import com.tripbler.backend.assistant.dto.AssistantMessageRequest;
import com.tripbler.backend.assistant.dto.AssistantMessageRequest.ActionResult;
import com.tripbler.backend.assistant.dto.AssistantMessageRequest.InputType;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse;
import com.tripbler.backend.assistant.engine.AppActions;
import com.tripbler.backend.assistant.engine.TurnContext;
import com.tripbler.backend.assistant.engine.TurnContext.TurnAbandonedException;
import com.tripbler.backend.assistant.engine.TurnOutcome;
import com.tripbler.backend.assistant.engine.TurnProcessor;
import com.tripbler.backend.assistant.llm.AssistantLanguageModel;
import com.tripbler.backend.assistant.llm.LlmBudget;
import com.tripbler.backend.assistant.memory.ConversationMemory;
import com.tripbler.backend.assistant.memory.ConversationMemory.HistoryTurn;
import com.tripbler.backend.assistant.memory.ConversationState;
import com.tripbler.backend.assistant.memory.ConversationState.InFlightTurn;
import com.tripbler.backend.assistant.memory.ConversationStore;
import com.tripbler.backend.assistant.request.AssistantLimiter;
import com.tripbler.backend.assistant.request.RequestLedger;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.TooManyRequestsException;

import jakarta.annotation.PreDestroy;

/**
 * 집사 요청의 흐름: 재전송 확인 → 대화 찾기 → 호출 한도 → 턴 등록(이전 턴 대체) → 처리 → 유효할 때만 기억 반영.
 * 계약: docs/assistant-api/lifecycle.md 8절.
 *
 * <p>턴은 작업 스레드에서 처리하고 요청 스레드는 20초까지 기다린다. 취소·대체·시간 초과는 응답 future를 먼저 끝내고,
 * 늦게 끝난 처리 결과는 기억에 쓰지 않는다. 로그에는 ID, 상태, 오류 코드, 모델 ID, LLM 호출 수, 처리 시간만 남긴다.
 */
@Service
public class AssistantService {

    public static final Duration REQUEST_TIMEOUT = Duration.ofSeconds(20);
    // 처리 중인 같은 요청을 기다리는 재전송의 상한. 앱 대기(25초)보다 짧지 않게 둔다.
    static final Duration DUPLICATE_WAIT = Duration.ofSeconds(25);
    // 처리 자리가 없어 받지 못한 요청의 Retry-After(초).
    static final long BUSY_RETRY_AFTER_SECONDS = 5;

    private static final Logger log = LoggerFactory.getLogger(AssistantService.class);

    private final ConversationStore conversations;
    private final RequestLedger ledger;
    private final AssistantLimiter limiter;
    private final TurnProcessor processor;
    private final AssistantLanguageModel model;
    private final Clock clock;
    private final ExecutorService executor;
    private final boolean enabled;
    private final Duration requestTimeout;

    @Autowired
    public AssistantService(
        ConversationStore conversations,
        RequestLedger ledger,
        AssistantLimiter limiter,
        TurnProcessor processor,
        AssistantLanguageModel model,
        @Value("${assistant.enabled:true}") boolean enabled
    ) {
        this(conversations, ledger, limiter, processor, model, Clock.systemUTC(), defaultExecutor(), enabled,
            REQUEST_TIMEOUT);
    }

    public AssistantService(
        ConversationStore conversations,
        RequestLedger ledger,
        AssistantLimiter limiter,
        TurnProcessor processor,
        AssistantLanguageModel model,
        Clock clock,
        ExecutorService executor,
        boolean enabled,
        Duration requestTimeout
    ) {
        this.conversations = conversations;
        this.ledger = ledger;
        this.limiter = limiter;
        this.processor = processor;
        this.model = model;
        this.clock = clock;
        this.executor = executor;
        this.enabled = enabled;
        this.requestTimeout = requestTimeout;
    }

    // 동시 처리 상한(전체 8개)보다 넉넉히 둔다. 시간 초과·취소된 턴은 외부 호출이 끝날 때까지 스레드를 쥘 수 있다.
    private static ExecutorService defaultExecutor() {
        AtomicInteger number = new AtomicInteger();
        return new ThreadPoolExecutor(0, 32, 60, TimeUnit.SECONDS, new SynchronousQueue<>(), runnable -> {
            Thread thread = new Thread(runnable, "assistant-turn-" + number.incrementAndGet());
            thread.setDaemon(true);
            return thread;
        });
    }

    @PreDestroy
    void shutdown() {
        executor.shutdownNow();
    }

    public AssistantMessageResponse handleMessage(
        String userId, String clientIp, AssistantMessageRequest request, String bodyHash
    ) {
        if (!enabled || !model.available()) {
            throw new BusinessException(ErrorCode.ASSISTANT_UNAVAILABLE);
        }
        String problem = request.inputProblem();
        if (problem != null) {
            throw new BusinessException(ErrorCode.INVALID_REQUEST, problem);
        }
        if (request.actionsVersion() < AppActions.ACTIONS_VERSION) {
            throw new BusinessException(ErrorCode.INVALID_REQUEST, "실행 지시 버전이 올바르지 않습니다.");
        }

        RequestLedger.Begin begin;
        try {
            begin = ledger.begin(userId, request.requestId(), bodyHash);
        } catch (RequestLedger.LedgerFullException exception) {
            throw new TooManyRequestsException(BUSY_RETRY_AFTER_SECONDS);
        }
        if (begin.conflict()) {
            throw new BusinessException(ErrorCode.INVALID_REQUEST, "같은 요청 ID로 다른 내용을 보냈습니다.");
        }
        if (!begin.fresh()) {
            // 재전송: 실행하지 않고 처음 요청의 응답을 준다(처리 중이면 기다림). 호출 한도에 세지 않는다.
            CompletableFuture<AssistantMessageResponse> original = begin.entry().response();
            if (original.isDone()) {
                return await(original, DUPLICATE_WAIT);
            }
            // 기다리는 동안 요청 스레드를 쥐므로 사용자별 대기 수를 제한한다(넘으면 429).
            limiter.acquireDuplicateWait(userId);
            try {
                return await(original, DUPLICATE_WAIT);
            } finally {
                limiter.releaseDuplicateWait(userId);
            }
        }

        RequestLedger.Entry entry = begin.entry();
        try {
            return run(userId, clientIp, request, entry, begin.cancelledBeforeArrival());
        } catch (RuntimeException exception) {
            ledger.forget(userId, request.requestId(), entry);
            entry.response().completeExceptionally(exception);
            throw exception;
        }
    }

    /** 처리 중인 요청 취소. 이미 끝났거나 모르는 요청이어도 성공이다(먼저 온 취소는 기억). */
    public void cancel(String userId, String requestId) {
        RequestLedger.Entry entry = ledger.cancel(userId, requestId);
        if (entry == null || entry.conversationId() == null) {
            return;
        }
        conversations.find(userId, entry.conversationId())
            .ifPresent(state -> endInFlight(state, requestId, "USER_CANCELLED"));
    }

    /** 대화 삭제. 없는 대화나 다른 사용자의 대화여도 성공이며, 다른 사용자의 대화는 지우지 않는다. */
    public void deleteConversation(String userId, String conversationId) {
        conversations.remove(userId, conversationId)
            .ifPresent(state -> endInFlight(state, null, "USER_CANCELLED"));
    }

    private AssistantMessageResponse run(
        String userId, String clientIp, AssistantMessageRequest request, RequestLedger.Entry entry,
        boolean cancelledBeforeArrival
    ) {
        ConversationState existing = null;
        if (request.conversationId() != null) {
            existing = conversations.find(userId, request.conversationId())
                .orElseThrow(() -> new BusinessException(ErrorCode.ASSISTANT_CONVERSATION_NOT_FOUND));
        }

        if (cancelledBeforeArrival) {
            AssistantMessageResponse cancelled = response(request.requestId(), request.conversationId(), null,
                TurnOutcome.cancelled("USER_CANCELLED"));
            entry.response().complete(cancelled);
            return cancelled;
        }

        limiter.acquireSlot(userId);
        try {
            limiter.acquireRate(userId, request.input().type() == InputType.text);
            ConversationState state = existing != null ? existing : conversations.create(userId);
            entry.setConversationId(state.id());
            return runTurn(userId, clientIp, request, entry, state);
        } finally {
            limiter.release(userId);
        }
    }

    private AssistantMessageResponse runTurn(
        String userId, String clientIp, AssistantMessageRequest request, RequestLedger.Entry entry,
        ConversationState state
    ) {
        long startedAt = System.nanoTime();
        InFlightTurn turn;
        InFlightTurn previous;
        ConversationMemory working;
        synchronized (state) {
            state.touch(clock.instant());
            applyActionResults(state.memory(), request.lastActionResults());
            previous = state.inFlight();
            turn = new InFlightTurn(request.requestId(), state.nextTurnSeq(), entry.response());
            state.setInFlight(turn);
            working = state.memory().copy();
        }
        if (previous != null) {
            // 같은 대화에 새 요청이 왔다: 처리 중이던 요청은 대체됨으로 끝나고 그 결과는 반영되지 않는다.
            previous.response().complete(response(previous.requestId(), state.id(), previous.turnSeq(),
                TurnOutcome.cancelled("SUPERSEDED")));
        }
        if (entry.cancelRequested()) {
            endInFlight(state, request.requestId(), "USER_CANCELLED");
        }

        BooleanSupplier active = () -> state.isCurrent(turn) && !turn.response().isDone();
        // 취소·대체·시간 초과된 턴은 LLM을 더 부르지 않는다(해석, 형식 오류 재요청, 답변 작성). 도구 호출 전은 처리기가 확인한다.
        LlmBudget budget = new LlmBudget(model, () -> {
            if (!active.getAsBoolean()) {
                throw new TurnAbandonedException();
            }
        });
        TurnContext ctx = new TurnContext(userId, clientIp, request.context(), working, budget, clock.instant(), null,
            active);

        try {
            executor.execute(() -> process(state, turn, ctx, request));
        } catch (RejectedExecutionException exception) {
            synchronized (state) {
                if (state.isCurrent(turn)) {
                    state.setInFlight(null);
                }
            }
            throw new TooManyRequestsException(BUSY_RETRY_AFTER_SECONDS);
        }

        AssistantMessageResponse result;
        try {
            result = turn.response().get(requestTimeout.toMillis(), TimeUnit.MILLISECONDS);
        } catch (TimeoutException exception) {
            synchronized (state) {
                if (state.isCurrent(turn)) {
                    state.setInFlight(null);
                }
                turn.response().complete(response(request.requestId(), state.id(), turn.turnSeq(),
                    TurnOutcome.failed("ASSISTANT_TIMEOUT")));
            }
            result = turn.response().join();
        } catch (InterruptedException exception) {
            Thread.currentThread().interrupt();
            throw new BusinessException(ErrorCode.INTERNAL_SERVER_ERROR);
        } catch (ExecutionException exception) {
            throw exception.getCause() instanceof RuntimeException runtime
                ? runtime
                : new BusinessException(ErrorCode.INTERNAL_SERVER_ERROR);
        }

        log.info("집사 요청: requestId={} status={} errorCode={} model={} llmCalls={} elapsedMs={}",
            request.requestId(), result.status(), result.errorCode(), model.modelId(), budget.used(),
            (System.nanoTime() - startedAt) / 1_000_000);
        return result;
    }

    private void process(ConversationState state, InFlightTurn turn, TurnContext ctx, AssistantMessageRequest request) {
        TurnOutcome outcome;
        try {
            outcome = processor.process(ctx, request.input());
        } catch (TurnAbandonedException abandoned) {
            return;
        } catch (RuntimeException exception) {
            log.error("집사 턴 처리 실패: requestId={} error={}", request.requestId(), exception.getClass().getSimpleName());
            synchronized (state) {
                if (state.isCurrent(turn)) {
                    state.setInFlight(null);
                }
                turn.response().completeExceptionally(new BusinessException(ErrorCode.INTERNAL_SERVER_ERROR));
            }
            return;
        }

        synchronized (state) {
            if (!state.isCurrent(turn) || turn.response().isDone()) {
                // 취소·대체·시간 초과된 턴: 결과를 기억과 응답 어디에도 반영하지 않는다.
                return;
            }
            ctx.memory().addHistory(new HistoryTurn(historyUserText(request), outcome.historyText()));
            state.replaceMemory(ctx.memory());
            state.setInFlight(null);
            state.touch(clock.instant());
            turn.response().complete(response(request.requestId(), state.id(), turn.turnSeq(), outcome));
        }
    }

    /** 처리 중인 턴을 취소 상태로 끝낸다. requestId가 null이면 어떤 턴이든 끝낸다. */
    private void endInFlight(ConversationState state, String requestId, String errorCode) {
        synchronized (state) {
            InFlightTurn turn = state.inFlight();
            if (turn == null || (requestId != null && !turn.requestId().equals(requestId))) {
                return;
            }
            state.setInFlight(null);
            turn.response().complete(response(turn.requestId(), state.id(), turn.turnSeq(),
                TurnOutcome.cancelled(errorCode)));
        }
    }

    /**
     * 지난 응답의 실행 결과를 실행 상태에 반영한다. 발급하지 않은 actionId는 무시하고 끝난 상태는 바꾸지 않는다.
     * 앱이 표시하지 못한 장소 목록은 참조하지 않게 지운다. errorCode는 쓰지 않는다(로그 전용).
     */
    private static void applyActionResults(ConversationMemory memory, List<ActionResult> results) {
        if (results == null) {
            return;
        }
        for (ActionResult result : results) {
            var issued = memory.issuedAction(result.actionId());
            if (issued.isEmpty() || !memory.finishAction(result.actionId(), result.status().name())) {
                continue;
            }
            String resultSetId = issued.get().resultSetId();
            if (resultSetId != null && result.status() != AssistantMessageRequest.ActionStatus.succeeded) {
                memory.dropResultSet(resultSetId);
            }
        }
    }

    private static String historyUserText(AssistantMessageRequest request) {
        return switch (request.input().type()) {
            case text -> request.input().trimmedText();
            case choice -> "[선택지를 골랐어요]";
            case location -> "[현재 위치를 보냈어요]";
        };
    }

    private static AssistantMessageResponse response(
        String requestId, String conversationId, Long turnSeq, TurnOutcome outcome
    ) {
        return new AssistantMessageResponse(requestId, conversationId, turnSeq, AppActions.ACTIONS_VERSION,
            outcome.status(), outcome.errorCode(), outcome.retryAfterSeconds(), outcome.message(), outcome.actions(),
            outcome.pending());
    }

    private static AssistantMessageResponse await(CompletableFuture<AssistantMessageResponse> future, Duration wait) {
        try {
            return future.get(wait.toMillis(), TimeUnit.MILLISECONDS);
        } catch (TimeoutException exception) {
            throw new TooManyRequestsException(BUSY_RETRY_AFTER_SECONDS);
        } catch (InterruptedException exception) {
            Thread.currentThread().interrupt();
            throw new BusinessException(ErrorCode.INTERNAL_SERVER_ERROR);
        } catch (ExecutionException exception) {
            throw exception.getCause() instanceof RuntimeException runtime
                ? runtime
                : new BusinessException(ErrorCode.INTERNAL_SERVER_ERROR);
        }
    }
}
