package com.tripbler.backend.assistant.interpret;

import java.util.List;

import org.springframework.stereotype.Component;

import com.tripbler.backend.assistant.interpret.InterpretationParser.InvalidInterpretationException;
import com.tripbler.backend.assistant.llm.AssistantLanguageModel;
import com.tripbler.backend.assistant.llm.LlmBudget;

/**
 * 요청 문장을 LLM 구조화된 출력으로 해석한다. 형식이 맞지 않으면 한 번 다시 요청하고(호출 상한에 셈),
 * 그래도 맞지 않으면 {@link NotUnderstoodException}을 던진다. 호출 실패는 AssistantModelException 그대로다.
 */
@Component
public class Interpreter {

    static final int MAX_OUTPUT_TOKENS = 2048;
    static final int FORMAT_ATTEMPTS = 2;

    private final InterpretationParser parser = new InterpretationParser();

    public Interpretation interpret(
        LlmBudget budget,
        List<AssistantLanguageModel.Turn> history,
        String text,
        String pendingDescription
    ) {
        var request = new AssistantLanguageModel.LlmRequest(
            InterpretationPrompt.SYSTEM_PROMPT,
            history,
            InterpretationPrompt.userMessage(text, pendingDescription),
            InterpretationSchema.SCHEMA,
            MAX_OUTPUT_TOKENS);

        for (int attempt = 1; attempt <= FORMAT_ATTEMPTS; attempt++) {
            String output = budget.complete(request);
            try {
                return parser.parse(output);
            } catch (InvalidInterpretationException exception) {
                if (attempt == FORMAT_ATTEMPTS || !budget.hasRemaining()) {
                    break;
                }
            }
        }
        throw new NotUnderstoodException();
    }

    /** 해석 출력이 재요청 뒤에도 형식에 맞지 않는다(ASSISTANT_NOT_UNDERSTOOD). */
    public static final class NotUnderstoodException extends RuntimeException {
        public NotUnderstoodException() {
            super("not-understood");
        }
    }
}
