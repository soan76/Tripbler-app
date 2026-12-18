package com.tripbler.backend.assistant.intent;

import org.springframework.stereotype.Component;

import com.tripbler.backend.common.text.DisplayText;
import com.tripbler.backend.assistant.engine.Questions;
import com.tripbler.backend.assistant.engine.Templates;
import com.tripbler.backend.assistant.engine.TurnContext;
import com.tripbler.backend.assistant.engine.TurnOutcome;
import com.tripbler.backend.assistant.interpret.Interpretation.IntentCall;
import com.tripbler.backend.assistant.interpret.Interpretation.Slots;
import com.tripbler.backend.assistant.memory.ConversationMemory.LastAction;
import com.tripbler.backend.assistant.normalize.LanguageNormalizer;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.translation.dto.TranslationRequest;
import com.tripbler.backend.translation.dto.TranslationResponse;
import com.tripbler.backend.translation.service.TranslationService;

/**
 * 문장 번역. 기존 TranslationService(모델 자동 선택, 원문 언어 자동)를 부르고 기존 번역 한도를 따른다.
 * 이 호출의 AI 사용은 집사 LLM 호출 상한에 세지 않는다. 번역문은 고치지 않는다.
 */
@Component
public class TranslationIntentHandler {

    static final String AUTO = "auto";

    private final TranslationService translationService;

    public TranslationIntentHandler(TranslationService translationService) {
        this.translationService = translationService;
    }

    public TurnOutcome translate(TurnContext ctx, IntentCall call) {
        Slots slots = call.slots();
        String text = slots.text();
        if (text == null && slots.usePreviousAnswer()) {
            text = ctx.memory().lastAnswerText();
        }
        if (text == null || text.isBlank()) {
            return Questions.ask(ctx, call, "text", "ask.translationText", null);
        }
        if (slots.targetLanguage() == null || slots.targetLanguage().isEmpty()) {
            return Questions.ask(ctx, call, "targetLanguage", "ask.targetLanguage", null);
        }
        String target = LanguageNormalizer.resolve(slots.targetLanguage()).orElse(null);
        if (target == null) {
            return TurnOutcome.unsupported(Templates.of("unsupported.language", "text", slots.targetLanguage().text()));
        }

        ctx.ensureActive();
        TranslationResponse response;
        try {
            response = translationService.translate(ctx.userId(), ctx.clientIp(),
                new TranslationRequest(text, AUTO, target, AUTO));
        } catch (RuntimeException exception) {
            return ToolFailures.toOutcome(exception, ErrorCode.TRANSLATION_PROVIDER_UNAVAILABLE);
        }

        ctx.memory().setLastAction(new LastAction(call.intent(), slots));
        // 화면에 보인 것과 같은 정리된 번역문을 이어 번역("그걸 영어로")에 쓴다.
        ctx.memory().setLastAnswerText(DisplayText.cleanKeepingDirectionMarks(response.translatedText()));
        return TurnOutcome.completed(Templates.of("translation.result",
            "sourceLanguageCode", response.sourceLanguageCode(),
            "targetLanguageCode", response.targetLanguageCode(),
            "translatedText", response.translatedText(),
            "usedModelName", response.usedModel() == null ? null : response.usedModel().name()));
    }
}
