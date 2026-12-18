package com.tripbler.backend.assistant.engine;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Objects;

import com.tripbler.backend.assistant.dto.AssistantMessageResponse.Choice;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse.Pending;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse.TemplateMessage;
import com.tripbler.backend.assistant.interpret.Interpretation.IntentCall;
import com.tripbler.backend.assistant.memory.PendingAction;
import com.tripbler.backend.assistant.memory.PendingAction.ChoiceKind;
import com.tripbler.backend.assistant.memory.PendingAction.Kind;
import com.tripbler.backend.assistant.memory.ServerIds;

/**
 * 되묻기와 대기 작업을 만든다. 대화마다 대기 작업은 하나이고, 새로 만들면 이전 것은 끝난다.
 * 같은 항목을 두 번 물어도 채워지지 않으면 더 묻지 않고 ask.gaveUp으로 끝낸다.
 */
public final class Questions {

    public static final Duration PENDING_TTL = Duration.ofMinutes(5);
    static final int MAX_ASKS_PER_SLOT = 2;

    /** 선택지 하나: 종류, 값(통화 코드·장소 ID·accept·decline), 버튼 문구. */
    public record Option(ChoiceKind kind, String value, TemplateMessage label) {
    }

    private Questions() {
    }

    /** 빈 매개변수를 묻는다(clarification). */
    public static TurnOutcome ask(TurnContext ctx, IntentCall call, String slot, String templateId, String userText) {
        return askWithChoices(ctx, call, slot, Templates.of(templateId, "text", userText), List.of());
    }

    /** 후보 중 하나를 고르게 한다(choice). 문장으로 답해도 된다. */
    public static TurnOutcome choose(
        TurnContext ctx, IntentCall call, String slot, TemplateMessage question, List<Option> options
    ) {
        return askWithChoices(ctx, call, slot, question, options);
    }

    /** 결과 뒤에 이어서 할 작업(continue). 수락·거절 버튼을 붙인다. */
    public static Pending offerContinue(TurnContext ctx, IntentCall next, TemplateMessage question) {
        List<Option> options = List.of(
            new Option(ChoiceKind.ACCEPT, "accept", Templates.of("choice.accept")),
            new Option(ChoiceKind.DECLINE, "decline", Templates.of("choice.decline")));
        return store(ctx, Kind.CONTINUE, next, null, 1, question, options);
    }

    /** 주변 검색에 기기 위치를 요청한다(location). */
    public static TurnOutcome askLocation(TurnContext ctx, IntentCall call, String userText) {
        return TurnOutcome.needsInput(
            store(ctx, Kind.LOCATION, call, "location", 1, Templates.of("ask.location", "text", userText), List.of()));
    }

    private static TurnOutcome askWithChoices(
        TurnContext ctx, IntentCall call, String slot, TemplateMessage question, List<Option> options
    ) {
        int askCount = 1;
        PendingAction answering = ctx.answering();
        if (answering != null && Objects.equals(answering.askedSlot(), slot)
            && answering.call() != null && answering.call().intent() == call.intent()) {
            askCount = answering.askCount() + 1;
        }
        if (askCount > MAX_ASKS_PER_SLOT) {
            ctx.memory().setPending(null);
            return TurnOutcome.completed(Templates.of("ask.gaveUp"));
        }
        Kind kind = options.isEmpty() ? Kind.CLARIFICATION : Kind.CHOICE;
        return TurnOutcome.needsInput(store(ctx, kind, call, slot, askCount, question, options));
    }

    private static Pending store(
        TurnContext ctx, Kind kind, IntentCall call, String slot, int askCount, TemplateMessage question,
        List<Option> options
    ) {
        List<PendingAction.Choice> choices = new ArrayList<>();
        for (Option option : options) {
            choices.add(new PendingAction.Choice(ServerIds.newId("ch_"), option.kind(), option.value(), option.label()));
        }
        PendingAction pending = new PendingAction(ServerIds.newId("p_"), kind, call, slot, askCount, question, choices,
            ctx.now().plus(PENDING_TTL), null);
        ctx.memory().setPending(pending);
        return toDto(pending);
    }

    static Pending toDto(PendingAction pending) {
        List<Choice> choices = pending.choices().stream()
            .map(choice -> new Choice(choice.choiceId(), choice.label()))
            .toList();
        return new Pending(pending.pendingId(), pending.kind().id(), pending.question(), choices,
            (int) PENDING_TTL.toSeconds());
    }
}
