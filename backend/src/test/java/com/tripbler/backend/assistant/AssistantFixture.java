package com.tripbler.backend.assistant;

import static org.mockito.Mockito.mock;

import java.math.BigDecimal;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

import com.tripbler.backend.assistant.dto.AssistantMessageRequest;
import com.tripbler.backend.assistant.dto.AssistantMessageRequest.ActionResult;
import com.tripbler.backend.assistant.dto.AssistantMessageRequest.Context;
import com.tripbler.backend.assistant.dto.AssistantMessageRequest.Input;
import com.tripbler.backend.assistant.dto.AssistantMessageRequest.InputType;
import com.tripbler.backend.assistant.dto.AssistantMessageRequest.MapContext;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse;
import com.tripbler.backend.assistant.engine.TurnProcessor;
import com.tripbler.backend.assistant.intent.AnswerWriter;
import com.tripbler.backend.assistant.intent.AppOpenIntentHandler;
import com.tripbler.backend.assistant.intent.ConversationIntentHandler;
import com.tripbler.backend.assistant.intent.CryptoIntentHandler;
import com.tripbler.backend.assistant.intent.ExchangeIntentHandler;
import com.tripbler.backend.assistant.intent.PlaceIntentHandler;
import com.tripbler.backend.assistant.intent.TranslationIntentHandler;
import com.tripbler.backend.assistant.interpret.Interpreter;
import com.tripbler.backend.assistant.memory.ConversationStore;
import com.tripbler.backend.assistant.request.AssistantLimiter;
import com.tripbler.backend.assistant.request.RequestLedger;
import com.tripbler.backend.assistant.service.AssistantService;
import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.crypto.service.CryptoService;
import com.tripbler.backend.exchange.service.ExchangeService;
import com.tripbler.backend.place.service.PlaceService;
import com.tripbler.backend.translation.service.TranslationService;

/**
 * 집사 서비스 전체를 가짜 LLM과 대역 Service로 조립한다. 실제 외부 API를 부르지 않는다.
 */
public final class AssistantFixture implements AutoCloseable {

    public static final String USER = "user-1";

    public final FakeLanguageModel model = new FakeLanguageModel();
    public final PlaceService places = mock(PlaceService.class);
    public final ExchangeService exchange = mock(ExchangeService.class);
    public final CryptoService crypto = mock(CryptoService.class);
    public final TranslationService translation = mock(TranslationService.class);
    public final MutableClock clock = new MutableClock(Instant.parse("2026-12-17T01:00:00Z"));
    public final ConversationStore conversations;
    public final RequestLedger ledger;
    public final AssistantService service;
    private final ExecutorService executor = Executors.newCachedThreadPool();

    public AssistantFixture() {
        this(Duration.ofSeconds(5), 100);
    }

    public AssistantFixture(Duration requestTimeout, int capacity) {
        AtomicInteger ids = new AtomicInteger();
        conversations = new ConversationStore(clock, capacity, () -> "c_" + ids.incrementAndGet());
        ledger = new RequestLedger(clock, capacity);
        TurnProcessor processor = new TurnProcessor(
            new Interpreter(),
            new PlaceIntentHandler(places),
            new ExchangeIntentHandler(exchange),
            new CryptoIntentHandler(crypto),
            new TranslationIntentHandler(translation),
            new AppOpenIntentHandler(),
            new ConversationIntentHandler(new AnswerWriter()));
        service = new AssistantService(conversations, ledger, new AssistantLimiter(new AuthRateLimiter()), processor,
            model, clock, executor, true, requestTimeout);
    }

    public AssistantMessageResponse send(AssistantMessageRequest request) {
        return send(USER, request);
    }

    public AssistantMessageResponse send(String userId, AssistantMessageRequest request) {
        return service.handleMessage(userId, "127.0.0.1", request, hash(request));
    }

    /** 테스트용 본문 해시: 같은 요청이면 같은 값. */
    public static String hash(AssistantMessageRequest request) {
        return Integer.toHexString(request.hashCode());
    }

    /** 작업 스레드에 남은 처리(취소·시간 초과 뒤 늦게 끝나는 턴 포함)가 모두 끝날 때까지 기다린다. 이후 요청은 받지 않는다. */
    public boolean awaitWorkers() throws InterruptedException {
        executor.shutdown();
        return executor.awaitTermination(5, TimeUnit.SECONDS);
    }

    @Override
    public void close() {
        executor.shutdownNow();
    }

    // ---- 요청 만들기 ----

    public static Context context() {
        return new Context("KRW", List.of(), null);
    }

    public static Context context(List<String> placeIds, String selectedPlaceId) {
        return new Context("KRW", List.of(), new MapContext(null, placeIds, selectedPlaceId));
    }

    public static AssistantMessageRequest text(String conversationId, String text) {
        return text(conversationId, text, context());
    }

    public static AssistantMessageRequest text(String conversationId, String text, Context context) {
        return new AssistantMessageRequest(UUID.randomUUID().toString(), conversationId, 1,
            new Input(InputType.text, text, null, null, null, null), context, List.of());
    }

    public static AssistantMessageRequest text(
        String conversationId, String text, Context context, List<ActionResult> lastActionResults
    ) {
        return new AssistantMessageRequest(UUID.randomUUID().toString(), conversationId, 1,
            new Input(InputType.text, text, null, null, null, null), context, lastActionResults);
    }

    public static AssistantMessageRequest choice(String conversationId, String pendingId, String choiceId) {
        return new AssistantMessageRequest(UUID.randomUUID().toString(), conversationId, 1,
            new Input(InputType.choice, null, pendingId, choiceId, null, null), context(), List.of());
    }

    public static AssistantMessageRequest location(String conversationId, String pendingId, double lat, double lng) {
        return new AssistantMessageRequest(UUID.randomUUID().toString(), conversationId, 1,
            new Input(InputType.location, null, pendingId, null, BigDecimal.valueOf(lat), BigDecimal.valueOf(lng)),
            context(), List.of());
    }

    /** 시각을 앞으로 돌릴 수 있는 시계. */
    public static final class MutableClock extends Clock {
        private volatile Instant now;

        public MutableClock(Instant start) {
            this.now = start;
        }

        public void advance(Duration duration) {
            now = now.plus(duration);
        }

        @Override
        public ZoneId getZone() {
            return ZoneOffset.UTC;
        }

        @Override
        public Clock withZone(ZoneId zone) {
            return this;
        }

        @Override
        public Instant instant() {
            return now;
        }
    }
}
