package com.tripbler.backend.assistant.intent;

import java.util.List;

import org.springframework.stereotype.Component;

import com.tripbler.backend.assistant.engine.Questions;
import com.tripbler.backend.assistant.engine.Templates;
import com.tripbler.backend.assistant.engine.TurnContext;
import com.tripbler.backend.assistant.engine.TurnOutcome;
import com.tripbler.backend.assistant.interpret.Interpretation.Confidence;
import com.tripbler.backend.assistant.interpret.Interpretation.Intent;
import com.tripbler.backend.assistant.interpret.Interpretation.IntentCall;
import com.tripbler.backend.assistant.interpret.Interpretation.Slots;
import com.tripbler.backend.assistant.interpret.Interpretation.Unsupported;
import com.tripbler.backend.assistant.llm.AssistantLanguageModel;
import com.tripbler.backend.assistant.llm.AssistantModelException;
import com.tripbler.backend.assistant.normalize.ScreenNormalizer;

/** 인사, 일반 질문(LLM 답변), 할 수 없는 요청. */
@Component
public class ConversationIntentHandler {

    private final AnswerWriter answerWriter;

    public ConversationIntentHandler(AnswerWriter answerWriter) {
        this.answerWriter = answerWriter;
    }

    public TurnOutcome greeting() {
        return TurnOutcome.completed(Templates.of("greeting.default"));
    }

    public TurnOutcome generalQuestion(TurnContext ctx, List<AssistantLanguageModel.Turn> history, String question) {
        ctx.ensureActive();
        String answer;
        try {
            answer = answerWriter.answer(ctx.budget(), history, question);
        } catch (AssistantModelException exception) {
            return TurnOutcome.failed("ASSISTANT_MODEL_UNAVAILABLE");
        }
        ctx.memory().setLastAnswerText(answer);
        return TurnOutcome.completed(Templates.of("answer.text", "text", answer));
    }

    /**
     * 할 수 없는 요청. 일정·면세(아직 안 만든 기능)나 범위 밖 요청에 열 만한 화면이 있으면 그 탭 열기를 제안한다.
     */
    public TurnOutcome unsupported(TurnContext ctx, Unsupported unsupported) {
        TurnOutcome outcome = TurnOutcome.unsupported(
            Templates.of("unsupported." + unsupported.kind().id(), "text", unsupported.text()));
        boolean suggestible = switch (unsupported.kind()) {
            case NOT_YET, OUT_OF_SCOPE -> true;
            default -> false;
        };
        ScreenNormalizer.Target target = suggestible
            ? ScreenNormalizer.resolve(unsupported.screen()).orElse(null)
            : null;
        if (target == null) {
            return outcome;
        }
        IntentCall open = new IntentCall(Intent.APP_OPEN, Confidence.HIGH, Slots.screenOnly(target.name()));
        return outcome.withPending(Questions.offerContinue(ctx, open,
            Templates.of("ask.openScreen", "target", target.name())));
    }
}
