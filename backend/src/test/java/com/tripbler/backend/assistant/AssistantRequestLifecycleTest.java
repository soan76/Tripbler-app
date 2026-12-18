package com.tripbler.backend.assistant;

import static com.tripbler.backend.assistant.AssistantFixture.text;
import static com.tripbler.backend.assistant.FakeLanguageModel.intent;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import com.tripbler.backend.assistant.dto.AssistantMessageRequest;
import com.tripbler.backend.assistant.dto.AssistantMessageRequest.Input;
import com.tripbler.backend.assistant.dto.AssistantMessageRequest.InputType;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.TooManyRequestsException;

// 요청의 수명: 재전송, 취소, 대체, 시간 초과, 보관 상한, 한도(계약 6~8절).
class AssistantRequestLifecycleTest {

    private AssistantFixture fixture = new AssistantFixture();

    @AfterEach
    void close() {
        fixture.close();
    }

    /** 첫 LLM 호출에서 멈추는 모델 출력. started가 열리면 처리 중이다. */
    private static String blockUntil(CountDownLatch started, CountDownLatch release) {
        started.countDown();
        try {
            release.await(5, TimeUnit.SECONDS);
        } catch (InterruptedException exception) {
            Thread.currentThread().interrupt();
        }
        return intent("greeting", "{}");
    }

    // ---- 재전송 ----

    @Test
    void 같은_requestId_재전송은_다시_실행하지_않고_같은_응답을_준다() {
        fixture.model.reply(intent("greeting", "{}"));
        AssistantMessageRequest request = text(null, "안녕");

        var first = fixture.send(request);
        var resent = fixture.send(request);

        assertThat(resent).isEqualTo(first);
        assertThat(fixture.model.calls()).isEqualTo(1);
        assertThat(fixture.conversations.size()).isEqualTo(1);
    }

    @Test
    void 처리_중에_재전송하면_기다렸다가_같은_응답을_받는다() throws Exception {
        CountDownLatch started = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        fixture.model.replyWith(llm -> blockUntil(started, release));
        AssistantMessageRequest request = text(null, "안녕");

        var first = CompletableFuture.supplyAsync(() -> fixture.send(request));
        assertThat(started.await(5, TimeUnit.SECONDS)).isTrue();
        var resent = CompletableFuture.supplyAsync(() -> fixture.send(request));
        release.countDown();

        assertThat(resent.get(5, TimeUnit.SECONDS)).isEqualTo(first.get(5, TimeUnit.SECONDS));
        assertThat(fixture.model.calls()).isEqualTo(1);
    }

    @Test
    void 처리_중인_요청을_기다리는_재전송이_사용자_상한을_넘으면_429다() throws Exception {
        CountDownLatch started = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        fixture.model.replyWith(llm -> blockUntil(started, release));
        AssistantMessageRequest request = text(null, "안녕");

        var first = CompletableFuture.supplyAsync(() -> fixture.send(request));
        assertThat(started.await(5, TimeUnit.SECONDS)).isTrue();
        List<CompletableFuture<AssistantMessageResponse>> waiters = new ArrayList<>();
        List<Thread> waiterThreads = new ArrayList<>();
        for (int i = 0; i < 2; i++) {
            CompletableFuture<AssistantMessageResponse> waiter = new CompletableFuture<>();
            Thread thread = new Thread(() -> {
                try {
                    waiter.complete(fixture.send(request));
                } catch (RuntimeException exception) {
                    waiter.completeExceptionally(exception);
                }
            });
            thread.start();
            waiters.add(waiter);
            waiterThreads.add(thread);
        }
        // 두 재전송이 원요청의 응답을 기다리기 시작할 때까지(시간 제한 대기 상태) 기다린다.
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(5);
        while (waiterThreads.stream().anyMatch(thread -> thread.getState() != Thread.State.TIMED_WAITING)) {
            assertThat(System.nanoTime()).isLessThan(deadline);
            Thread.sleep(10);
        }

        assertThatThrownBy(() -> fixture.send(request))
            .isInstanceOfSatisfying(TooManyRequestsException.class,
                error -> assertThat(error.getRetryAfterSeconds()).isPositive());
        release.countDown();

        AssistantMessageResponse answer = first.get(5, TimeUnit.SECONDS);
        for (var waiter : waiters) {
            assertThat(waiter.get(5, TimeUnit.SECONDS)).isEqualTo(answer);
        }
        // 대기 자리는 풀렸고, 끝난 요청의 재전송은 대기 없이 같은 응답이다.
        assertThat(fixture.send(request)).isEqualTo(answer);
        assertThat(fixture.model.calls()).isEqualTo(1);
    }

    @Test
    void 같은_requestId로_다른_본문을_보내면_400이다() {
        fixture.model.reply(intent("greeting", "{}"));
        AssistantMessageRequest request = text(null, "안녕");
        fixture.send(request);
        AssistantMessageRequest changed = new AssistantMessageRequest(request.requestId(), null, 1,
            new Input(InputType.text, "다른 말", null, null, null, null), AssistantFixture.context(), List.of());

        assertThatThrownBy(() -> fixture.send(changed))
            .isInstanceOfSatisfying(BusinessException.class,
                error -> assertThat(error.getErrorCode()).isEqualTo(ErrorCode.INVALID_REQUEST));
    }

    @Test
    void 다른_사용자의_같은_requestId는_따로_처리한다() {
        fixture.model.reply(intent("greeting", "{}"), intent("greeting", "{}"));
        AssistantMessageRequest request = text(null, "안녕");

        var mine = fixture.send(request);
        var theirs = fixture.send("user-2", request);

        assertThat(theirs.conversationId()).isNotEqualTo(mine.conversationId());
        assertThat(fixture.model.calls()).isEqualTo(2);
    }

    @Test
    void 처리_전에_실패한_요청은_같은_requestId로_다시_보낼_수_있다() {
        fixture.model.setAvailable(false);
        AssistantMessageRequest request = text(null, "안녕");
        assertThatThrownBy(() -> fixture.send(request)).isInstanceOf(BusinessException.class);

        fixture.model.setAvailable(true);
        fixture.model.reply(intent("greeting", "{}"));
        assertThat(fixture.send(request).status()).isEqualTo("completed");
    }

    // ---- 취소와 대체 ----

    @Test
    void 처리_중인_요청을_취소하면_즉시_cancelled를_받고_늦은_결과는_버린다() throws Exception {
        CountDownLatch started = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        fixture.model.replyWith(llm -> blockUntil(started, release));
        AssistantMessageRequest request = text(null, "안녕");

        var pending = CompletableFuture.supplyAsync(() -> fixture.send(request));
        assertThat(started.await(5, TimeUnit.SECONDS)).isTrue();
        fixture.service.cancel(AssistantFixture.USER, request.requestId());
        AssistantMessageResponse cancelled = pending.get(5, TimeUnit.SECONDS);
        release.countDown();

        assertThat(cancelled.status()).isEqualTo("cancelled");
        assertThat(cancelled.errorCode()).isEqualTo("USER_CANCELLED");
        assertThat(cancelled.message()).isNull();
        assertThat(cancelled.actions()).isEmpty();
        assertThat(cancelled.pending()).isNull();
        // 재전송해도 취소 응답이다.
        assertThat(fixture.send(request)).isEqualTo(cancelled);
    }

    @Test
    void 취소된_턴은_형식_오류_재요청으로_LLM을_다시_부르지_않는다() throws Exception {
        CountDownLatch started = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        // 첫 해석 출력이 깨져 있어, 턴이 살아 있으면 형식 오류 재요청(두 번째 호출)을 한다.
        fixture.model.replyWith(llm -> {
            blockUntil(started, release);
            return "not json";
        });
        fixture.model.reply(intent("greeting", "{}"));
        AssistantMessageRequest request = text(null, "안녕");

        var pending = CompletableFuture.supplyAsync(() -> fixture.send(request));
        assertThat(started.await(5, TimeUnit.SECONDS)).isTrue();
        fixture.service.cancel(AssistantFixture.USER, request.requestId());
        AssistantMessageResponse cancelled = pending.get(5, TimeUnit.SECONDS);
        release.countDown();
        assertThat(fixture.awaitWorkers()).isTrue();

        assertThat(fixture.model.calls()).isEqualTo(1);
        assertThat(cancelled.errorCode()).isEqualTo("USER_CANCELLED");
        // 이미 정해진 취소 결과는 바뀌지 않는다.
        assertThat(fixture.send(request)).isEqualTo(cancelled);
    }

    @Test
    void 요청보다_먼저_온_취소는_기억했다가_cancelled로_답한다() {
        AssistantMessageRequest request = text(null, "안녕");

        fixture.service.cancel(AssistantFixture.USER, request.requestId());
        var answer = fixture.send(request);

        assertThat(answer.status()).isEqualTo("cancelled");
        assertThat(fixture.model.calls()).isZero();
    }

    @Test
    void 끝난_요청이나_모르는_요청의_취소도_성공이다() {
        fixture.model.reply(intent("greeting", "{}"));
        AssistantMessageRequest request = text(null, "안녕");
        var done = fixture.send(request);

        fixture.service.cancel(AssistantFixture.USER, request.requestId());
        fixture.service.cancel("user-2", request.requestId());

        assertThat(fixture.send(request)).isEqualTo(done);
    }

    @Test
    void 같은_대화의_새_요청은_처리_중인_요청을_SUPERSEDED로_끝낸다() throws Exception {
        fixture.model.reply(intent("greeting", "{}"));
        String conversationId = fixture.send(text(null, "안녕")).conversationId();
        CountDownLatch started = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        fixture.model.replyWith(llm -> blockUntil(started, release));
        fixture.model.reply(intent("greeting", "{}"));

        var old = CompletableFuture.supplyAsync(() -> fixture.send(text(conversationId, "첫 질문")));
        assertThat(started.await(5, TimeUnit.SECONDS)).isTrue();
        var latest = fixture.send(text(conversationId, "아니 이걸로"));
        release.countDown();

        AssistantMessageResponse superseded = old.get(5, TimeUnit.SECONDS);
        assertThat(superseded.status()).isEqualTo("cancelled");
        assertThat(superseded.errorCode()).isEqualTo("SUPERSEDED");
        assertThat(latest.status()).isEqualTo("completed");
        assertThat(latest.turnSeq()).isGreaterThan(superseded.turnSeq());
    }

    @Test
    void 대화를_지우면_처리_중인_요청도_끝나고_대화는_404다() throws Exception {
        fixture.model.reply(intent("greeting", "{}"));
        String conversationId = fixture.send(text(null, "안녕")).conversationId();
        CountDownLatch started = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        fixture.model.replyWith(llm -> blockUntil(started, release));

        var pending = CompletableFuture.supplyAsync(() -> fixture.send(text(conversationId, "다음")));
        assertThat(started.await(5, TimeUnit.SECONDS)).isTrue();
        fixture.service.deleteConversation(AssistantFixture.USER, conversationId);
        release.countDown();

        assertThat(pending.get(5, TimeUnit.SECONDS).status()).isEqualTo("cancelled");
        assertThatThrownBy(() -> fixture.send(text(conversationId, "또")))
            .isInstanceOfSatisfying(BusinessException.class,
                error -> assertThat(error.getErrorCode()).isEqualTo(ErrorCode.ASSISTANT_CONVERSATION_NOT_FOUND));
    }

    @Test
    void 다른_사용자는_대화를_지울_수_없다() {
        fixture.model.reply(intent("greeting", "{}"), intent("greeting", "{}"));
        String conversationId = fixture.send(text(null, "안녕")).conversationId();

        fixture.service.deleteConversation("user-2", conversationId);

        assertThat(fixture.send(text(conversationId, "아직 있어?")).status()).isEqualTo("completed");
    }

    // ---- 시간 초과 ----

    @Test
    void 처리_시간을_넘으면_ASSISTANT_TIMEOUT으로_끝난다() throws Exception {
        fixture.close();
        fixture = new AssistantFixture(Duration.ofMillis(200), 100);
        CountDownLatch started = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        fixture.model.replyWith(llm -> blockUntil(started, release));

        var answer = fixture.send(text(null, "안녕"));
        release.countDown();

        assertThat(answer.status()).isEqualTo("failed");
        assertThat(answer.errorCode()).isEqualTo("ASSISTANT_TIMEOUT");
        assertThat(answer.actions()).isEmpty();
    }

    @Test
    void 시간_초과된_턴은_LLM을_다시_부르지_않고_결과도_바꾸지_않는다() throws Exception {
        fixture.close();
        fixture = new AssistantFixture(Duration.ofMillis(200), 100);
        CountDownLatch started = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        fixture.model.replyWith(llm -> {
            blockUntil(started, release);
            return "not json";
        });
        fixture.model.reply(intent("greeting", "{}"));
        AssistantMessageRequest request = text(null, "안녕");

        var answer = fixture.send(request);
        release.countDown();
        assertThat(fixture.awaitWorkers()).isTrue();

        assertThat(fixture.model.calls()).isEqualTo(1);
        assertThat(answer.errorCode()).isEqualTo("ASSISTANT_TIMEOUT");
        assertThat(fixture.send(request)).isEqualTo(answer);
    }

    // ---- 한도와 보관 상한 ----

    @Test
    void 사용자_1분_한도를_넘으면_429와_Retry_After다() {
        for (int i = 0; i < 11; i++) {
            fixture.model.reply(intent("greeting", "{}"));
        }
        for (int i = 0; i < 10; i++) {
            fixture.send(text(null, "안녕 " + i));
        }

        assertThatThrownBy(() -> fixture.send(text(null, "한 번 더")))
            .isInstanceOfSatisfying(TooManyRequestsException.class,
                error -> assertThat(error.getRetryAfterSeconds()).isPositive());
        assertThat(fixture.model.calls()).isEqualTo(10);
    }

    @Test
    void 대화_보관소가_가득_차면_가장_오래_쉰_대화를_지운다() {
        fixture.close();
        fixture = new AssistantFixture(Duration.ofSeconds(5), 2);
        for (int i = 0; i < 4; i++) {
            fixture.model.reply(intent("greeting", "{}"));
        }
        String oldest = fixture.send(text(null, "1")).conversationId();
        fixture.clock.advance(Duration.ofSeconds(1));
        String second = fixture.send(text(null, "2")).conversationId();
        fixture.clock.advance(Duration.ofSeconds(1));
        fixture.send(text(null, "3"));

        assertThat(fixture.conversations.size()).isEqualTo(2);
        assertThatThrownBy(() -> fixture.send(text(oldest, "있어?"))).isInstanceOf(BusinessException.class);
        assertThat(fixture.send(text(second, "있어?")).status()).isEqualTo("completed");
    }

    @Test
    void 요청_장부는_10분이_지나면_기록을_지운다() {
        fixture.model.reply(intent("greeting", "{}"), intent("greeting", "{}"));
        AssistantMessageRequest request = text(null, "안녕");
        fixture.send(request);

        fixture.clock.advance(Duration.ofMinutes(11));
        fixture.send(text(null, "다른 요청"));

        assertThat(fixture.ledger.size()).isEqualTo(1);
    }

    @Test
    void 설정으로_끄거나_키가_없으면_503이고_LLM을_부르지_않는다() {
        fixture.model.setAvailable(false);

        assertThatThrownBy(() -> fixture.send(text(null, "안녕")))
            .isInstanceOfSatisfying(BusinessException.class,
                error -> assertThat(error.getErrorCode()).isEqualTo(ErrorCode.ASSISTANT_UNAVAILABLE));
        assertThat(fixture.model.calls()).isZero();
    }

    @Test
    void 선택지_답에_pendingId가_없으면_400이다() {
        AssistantMessageRequest request = new AssistantMessageRequest(java.util.UUID.randomUUID().toString(), "c_1", 1,
            new Input(InputType.choice, null, null, "x", null, null), AssistantFixture.context(), List.of());

        assertThatThrownBy(() -> fixture.send(request))
            .isInstanceOfSatisfying(BusinessException.class,
                error -> assertThat(error.getErrorCode()).isEqualTo(ErrorCode.INVALID_REQUEST));
    }
}
