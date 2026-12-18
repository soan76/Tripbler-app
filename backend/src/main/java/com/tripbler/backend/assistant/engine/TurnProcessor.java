package com.tripbler.backend.assistant.engine;

import java.util.ArrayList;
import java.util.List;

import org.springframework.stereotype.Component;

import com.tripbler.backend.assistant.dto.AssistantMessageRequest.Input;
import com.tripbler.backend.assistant.interpret.Interpretation;
import com.tripbler.backend.assistant.interpret.Interpretation.Confidence;
import com.tripbler.backend.assistant.interpret.Interpretation.Intent;
import com.tripbler.backend.assistant.interpret.Interpretation.IntentCall;
import com.tripbler.backend.assistant.interpret.Interpretation.PendingReply;
import com.tripbler.backend.assistant.interpret.Interpretation.Slots;
import com.tripbler.backend.assistant.interpret.Interpreter;
import com.tripbler.backend.assistant.intent.AppOpenIntentHandler;
import com.tripbler.backend.assistant.intent.ConversationIntentHandler;
import com.tripbler.backend.assistant.intent.CryptoIntentHandler;
import com.tripbler.backend.assistant.intent.ExchangeIntentHandler;
import com.tripbler.backend.assistant.intent.PlaceIntentHandler;
import com.tripbler.backend.assistant.intent.TranslationIntentHandler;
import com.tripbler.backend.assistant.llm.AssistantLanguageModel;
import com.tripbler.backend.assistant.llm.AssistantModelException;
import com.tripbler.backend.assistant.memory.ConversationMemory;
import com.tripbler.backend.assistant.memory.ConversationMemory.HistoryTurn;
import com.tripbler.backend.assistant.memory.PendingAction;

/**
 * 턴 하나의 핵심 처리: 입력 종류에 따라 대기 작업에 답하거나, 문장을 해석해 의도별 처리기로 보낸다.
 *
 * <ul>
 *   <li>선택지·위치 답은 LLM 없이 대기 작업에 채운다. pendingId는 한 번만 쓴다.</li>
 *   <li>문장은 해석한 뒤, 대기 작업에 대한 답이면 빈칸을 채우고 아니면 새 요청으로 처리한다.</li>
 *   <li>복합 요청은 첫 의도만 실행하고 다음 의도는 "이어서 할까요?"로 남긴다.</li>
 * </ul>
 * 의도 → 처리기 대응표(허용 목록)는 {@link #execute}에 있다. 목록 밖의 의도는 해석 단계에서 이미 거절된다.
 */
@Component
public class TurnProcessor {

    /** 장소 종류·지역 답으로 그대로 쓸 문장의 최대 길이. 이보다 길면 단어가 아니라 문장으로 보고 다시 묻는다. */
    static final int MAX_PLAIN_ANSWER_LENGTH = 30;

    private final Interpreter interpreter;
    private final PlaceIntentHandler places;
    private final ExchangeIntentHandler exchange;
    private final CryptoIntentHandler crypto;
    private final TranslationIntentHandler translation;
    private final AppOpenIntentHandler appOpen;
    private final ConversationIntentHandler conversation;

    public TurnProcessor(
        Interpreter interpreter,
        PlaceIntentHandler places,
        ExchangeIntentHandler exchange,
        CryptoIntentHandler crypto,
        TranslationIntentHandler translation,
        AppOpenIntentHandler appOpen,
        ConversationIntentHandler conversation
    ) {
        this.interpreter = interpreter;
        this.places = places;
        this.exchange = exchange;
        this.crypto = crypto;
        this.translation = translation;
        this.appOpen = appOpen;
        this.conversation = conversation;
    }

    public TurnOutcome process(TurnContext ctx, Input input) {
        return switch (input.type()) {
            case choice -> choice(ctx, input.pendingId(), input.choiceId());
            case location -> location(ctx, input.pendingId(),
                input.latitude().doubleValue(), input.longitude().doubleValue());
            case text -> text(ctx, input.trimmedText());
        };
    }

    private TurnOutcome choice(TurnContext ctx, String pendingId, String choiceId) {
        PendingAction pending = livePending(ctx, pendingId);
        if (pending == null) {
            return TurnOutcome.failed("ASSISTANT_PENDING_ENDED");
        }
        PendingAction.Choice chosen = pending.choices().stream()
            .filter(choice -> choice.choiceId().equals(choiceId))
            .findFirst()
            .orElse(null);
        if (chosen == null) {
            return TurnOutcome.failed("ASSISTANT_PENDING_ENDED");
        }

        ctx.memory().setPending(null);
        TurnContext answering = ctx.withAnswering(pending);
        return switch (chosen.kind()) {
            case ACCEPT -> execute(answering, pending.call(), pending.next(), null);
            case DECLINE -> TurnOutcome.completed(Templates.of("pending.declined"));
            case CURRENCY -> execute(answering, new IntentCall(pending.call().intent(), Confidence.HIGH,
                pending.call().slots().withCurrencySlot(pending.askedSlot(), chosen.value())), pending.next(), null);
            case PLACE -> continueWith(answering,
                places.detailOf(answering, pending.call(), chosen.value()), pending.next());
        };
    }

    private TurnOutcome location(TurnContext ctx, String pendingId, double latitude, double longitude) {
        PendingAction pending = livePending(ctx, pendingId);
        if (pending == null || pending.kind() != PendingAction.Kind.LOCATION) {
            return TurnOutcome.failed("ASSISTANT_PENDING_ENDED");
        }
        ctx.memory().setPending(null);
        TurnContext answering = ctx.withAnswering(pending);
        return continueWith(answering, places.nearbyAt(answering, pending.call(), latitude, longitude), pending.next());
    }

    private TurnOutcome text(TurnContext ctx, String text) {
        ConversationMemory memory = ctx.memory();
        PendingAction pending = memory.pending();
        if (pending != null && pending.expired(ctx.now())) {
            memory.setPending(null);
            pending = null;
        }

        List<AssistantLanguageModel.Turn> history = historyForModel(memory);
        Interpretation interpretation;
        try {
            interpretation = interpreter.interpret(ctx.budget(), history, text,
                pending == null ? null : pending.describeForModel());
        } catch (AssistantModelException exception) {
            return TurnOutcome.failed("ASSISTANT_MODEL_UNAVAILABLE");
        } catch (Interpreter.NotUnderstoodException exception) {
            return TurnOutcome.failed("ASSISTANT_NOT_UNDERSTOOD");
        }

        if (pending != null) {
            TurnOutcome answered = answerPending(ctx, pending, interpretation, text);
            if (answered != null) {
                return answered;
            }
            // 질문과 상관없는 새 요청: 대기 작업을 버린다.
            memory.setPending(null);
        }
        return newRequest(ctx, interpretation, history, text);
    }

    /** 대기 작업에 대한 답이면 처리 결과, 새 요청이면 null. */
    private TurnOutcome answerPending(
        TurnContext ctx, PendingAction pending, Interpretation interpretation, String text
    ) {
        PendingReply reply = interpretation.pendingReply();
        if (reply == PendingReply.DECLINE) {
            ctx.memory().setPending(null);
            return TurnOutcome.completed(Templates.of("pending.declined"));
        }
        if (reply == PendingReply.ACCEPT && pending.kind() == PendingAction.Kind.CONTINUE) {
            ctx.memory().setPending(null);
            return execute(ctx.withAnswering(pending), pending.call(), pending.next(), null);
        }
        if (reply != PendingReply.ANSWER || pending.kind() == PendingAction.Kind.CONTINUE || pending.call() == null) {
            return null;
        }

        ctx.memory().setPending(null);
        TurnContext answering = ctx.withAnswering(pending);
        Slots answer = interpretation.intents().isEmpty() ? Slots.EMPTY : interpretation.intents().get(0).slots();
        String plainAnswer = plainAnswer(pending, interpretation, text);
        if (pending.kind() == PendingAction.Kind.LOCATION) {
            String region = answer.region() != null ? answer.region()
                : answer.query() != null ? answer.query() : plainAnswer;
            return continueWith(answering, places.nearbyInRegion(answering, pending.call(), region), pending.next());
        }
        if (plainAnswer != null && answer.query() == null) {
            if ("placeType".equals(pending.askedSlot()) && answer.placeType() == null) {
                answer = answer.withPlaceType(plainAnswer);
            } else if ("region".equals(pending.askedSlot()) && answer.region() == null) {
                answer = answer.withRegion(plainAnswer);
            }
        }
        IntentCall merged = new IntentCall(pending.call().intent(), Confidence.HIGH,
            pending.call().slots().overlay(answer));
        return execute(answering, merged, pending.next(), null);
    }

    /**
     * 장소 종류·지역 질문에 짧게 답했는데 모델이 칸을 비워 온 경우 쓸 사용자 문장. 가벼운 모델은 답이라고 판단하고도
     * slots를 빼는 경우가 있다(실측 2026-12-17). 모델이 같은 의도의 답이라고 밝힌 경우만 쓰고, 의도 없이 답이라고만
     * 하면 무엇을 채울지 알 수 없어 다시 묻는다. 검색어 검증(1~100자)은 장소 처리에서 한 번 더 한다.
     */
    private static String plainAnswer(PendingAction pending, Interpretation interpretation, String text) {
        boolean asksPlaceText = pending.kind() == PendingAction.Kind.LOCATION
            || "placeType".equals(pending.askedSlot()) || "region".equals(pending.askedSlot());
        if (!asksPlaceText || interpretation.intents().isEmpty()
            || interpretation.intents().get(0).intent() != pending.call().intent()) {
            return null;
        }
        String trimmed = text == null ? "" : text.strip();
        return trimmed.isEmpty() || trimmed.length() > MAX_PLAIN_ANSWER_LENGTH ? null : trimmed;
    }

    private TurnOutcome newRequest(
        TurnContext ctx, Interpretation interpretation, List<AssistantLanguageModel.Turn> history, String text
    ) {
        if (interpretation.intents().isEmpty()) {
            if (interpretation.unsupported() != null) {
                return conversation.unsupported(ctx, interpretation.unsupported());
            }
            return TurnOutcome.failed("ASSISTANT_NOT_UNDERSTOOD");
        }

        IntentCall first = withPrevious(ctx.memory(), interpretation.intents().get(0));
        if (first.confidence() == Confidence.LOW) {
            return Questions.ask(ctx, first, "rephrase", "ask.rephrase", null);
        }
        IntentCall next = interpretation.intents().size() > 1 ? interpretation.intents().get(1) : null;
        return execute(ctx, first, next, new GeneralQuestion(history, text));
    }

    private record GeneralQuestion(List<AssistantLanguageModel.Turn> history, String text) {
    }

    /** 의도 → 처리기 대응표. 처리 뒤 다음 의도가 있으면 {@link #continueWith}로 이어 간다. */
    private TurnOutcome execute(TurnContext ctx, IntentCall call, IntentCall next, GeneralQuestion question) {
        TurnOutcome outcome = switch (call.intent()) {
            case PLACE_SEARCH -> places.search(ctx, call);
            case PLACE_NEARBY -> places.nearby(ctx, call);
            case PLACE_DETAIL -> places.detail(ctx, call);
            case EXCHANGE_CONVERT -> exchange.convert(ctx, call);
            case EXCHANGE_RATE -> exchange.rate(ctx, call);
            case CRYPTO_PRICE -> crypto.price(ctx, call);
            case TRANSLATE_TEXT -> translation.translate(ctx, call);
            case APP_OPEN -> appOpen.open(ctx, call);
            case GREETING -> conversation.greeting();
            case GENERAL_QUESTION -> question == null
                ? TurnOutcome.completed(Templates.of("ask.rephrase", "text", null))
                : conversation.generalQuestion(ctx, question.history(), question.text());
        };

        return continueWith(ctx, outcome, next);
    }

    /**
     * 복합 요청의 다음 의도. 결과가 끝났고(completed·needs_app_action) 질문이 없으면 이어서 할지 묻고,
     * 첫 의도가 아직 질문 중이면(되묻기·위치 요청) 그 질문에 다음 의도를 붙여 둔다.
     */
    private static TurnOutcome continueWith(TurnContext ctx, TurnOutcome outcome, IntentCall next) {
        if (next == null) {
            return outcome;
        }
        PendingAction asking = ctx.memory().pending();
        if (outcome.pending() != null && asking != null && asking.kind() != PendingAction.Kind.CONTINUE) {
            ctx.memory().setPending(asking.withNext(next));
            return outcome;
        }
        boolean finished = TurnOutcome.COMPLETED.equals(outcome.status())
            || TurnOutcome.NEEDS_APP_ACTION.equals(outcome.status());
        if (!finished || outcome.pending() != null) {
            return outcome;
        }
        return outcome.withPending(Questions.offerContinue(ctx, next,
            Templates.of("ask.continue", "intent", next.intent().id())));
    }

    /** "그럼 5만 엔은?"처럼 직전 실행을 바꿔 다시 하는 요청이면 직전 매개변수에 바뀐 값만 덮어쓴다. */
    private static IntentCall withPrevious(ConversationMemory memory, IntentCall call) {
        ConversationMemory.LastAction last = memory.lastAction();
        if (!call.slots().usePrevious() || last == null || !sameFamily(last.intent(), call.intent())) {
            return call;
        }
        Intent intent = last.intent() == Intent.PLACE_NEARBY && call.slots().region() != null
            ? Intent.PLACE_SEARCH
            : last.intent();
        return new IntentCall(intent, call.confidence(), last.slots().overlay(call.slots()));
    }

    private static boolean sameFamily(Intent previous, Intent current) {
        return previous == current
            || isPlaceSearch(previous) && isPlaceSearch(current)
            || previous == Intent.EXCHANGE_CONVERT && current == Intent.EXCHANGE_RATE;
    }

    private static boolean isPlaceSearch(Intent intent) {
        return intent == Intent.PLACE_SEARCH || intent == Intent.PLACE_NEARBY;
    }

    /** 이 ID의 대기 작업이 아직 살아 있으면 돌려준다. 만료됐으면 지운다. */
    private static PendingAction livePending(TurnContext ctx, String pendingId) {
        PendingAction pending = ctx.memory().pending();
        if (pending == null || !pending.pendingId().equals(pendingId)) {
            return null;
        }
        if (pending.expired(ctx.now())) {
            ctx.memory().setPending(null);
            return null;
        }
        return pending;
    }

    private static List<AssistantLanguageModel.Turn> historyForModel(ConversationMemory memory) {
        List<AssistantLanguageModel.Turn> turns = new ArrayList<>();
        for (HistoryTurn turn : memory.history()) {
            turns.add(new AssistantLanguageModel.Turn("user", turn.userText()));
            turns.add(new AssistantLanguageModel.Turn("assistant", turn.assistantText()));
        }
        return turns;
    }
}
