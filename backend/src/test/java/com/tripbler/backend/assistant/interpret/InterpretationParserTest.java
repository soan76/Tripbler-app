package com.tripbler.backend.assistant.interpret;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.List;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import com.tripbler.backend.assistant.FakeLanguageModel;
import com.tripbler.backend.assistant.interpret.Interpretation.Intent;
import com.tripbler.backend.assistant.interpret.Interpretation.PendingReply;
import com.tripbler.backend.assistant.interpret.Interpretation.UnsupportedKind;
import com.tripbler.backend.assistant.interpret.InterpretationParser.InvalidInterpretationException;
import com.tripbler.backend.assistant.llm.AssistantModelException;
import com.tripbler.backend.assistant.llm.LlmBudget;

class InterpretationParserTest {

    private final InterpretationParser parser = new InterpretationParser();

    @Test
    @SuppressWarnings("unchecked")
    void 출력_형식은_의도마다_slots를_요구한다() {
        // 가벼운 모델은 생략할 수 있는 slots를 통째로 빼서 장소 종류 같은 값을 잃는다(실측 2026-12-17).
        var intents = (java.util.Map<String, Object>) ((java.util.Map<String, Object>) InterpretationSchema.SCHEMA
            .get("properties")).get("intents");
        var item = (java.util.Map<String, Object>) intents.get("items");
        assertThat((List<String>) item.get("required")).contains("intent", "confidence", "slots");
        assertThat(InterpretationPrompt.SYSTEM_PROMPT).contains("\"slots\":{\"placeType\":\"카페\"}");
    }

    @Test
    void 의도와_매개변수를_읽는다() {
        Interpretation result = parser.parse("""
            {"intents":[{"intent":"exchange.convert","confidence":"high",
              "slots":{"amount":{"text":"3만 엔","value":"30000"},"fromCurrency":{"text":"엔","value":"JPY"}}}]}
            """);

        assertThat(result.intents()).hasSize(1);
        var call = result.intents().get(0);
        assertThat(call.intent()).isEqualTo(Intent.EXCHANGE_CONVERT);
        assertThat(call.slots().amount().text()).isEqualTo("3만 엔");
        assertThat(call.slots().fromCurrency().value()).isEqualTo("JPY");
        assertThat(call.slots().toCurrency()).isNull();
    }

    @Test
    void 지원하지_않는_요청과_대기_작업_반응을_읽는다() {
        Interpretation result = parser.parse("""
            {"intents":[],"unsupported":{"kind":"notYet","text":"일정 추가","screen":"schedule"},"pendingReply":"decline"}
            """);

        assertThat(result.intents()).isEmpty();
        assertThat(result.unsupported().kind()).isEqualTo(UnsupportedKind.NOT_YET);
        assertThat(result.unsupported().screen()).isEqualTo("schedule");
        assertThat(result.pendingReply()).isEqualTo(PendingReply.DECLINE);
    }

    @ParameterizedTest
    @ValueSource(strings = {
        "not json",
        "[]",
        "{}",
        "{\"intents\":{}}",
        "{\"intents\":[]}",
        "{\"intents\":[{\"intent\":\"schedule.delete\",\"confidence\":\"high\"}]}",
        "{\"intents\":[{\"intent\":\"place.search\",\"confidence\":\"maybe\"}]}",
        "{\"intents\":[{\"intent\":\"place.search\",\"confidence\":\"high\",\"slots\":{\"radiusMeters\":\"500\"}}]}",
        "{\"intents\":[{\"intent\":\"place.detail\",\"confidence\":\"high\",\"slots\":{\"place\":{\"type\":\"id\"}}}]}",
        "{\"intents\":[],\"unsupported\":{\"kind\":\"deleteAll\"}}",
        "{\"intents\":[],\"pendingReply\":\"sure\"}"
    })
    void 형식이_맞지_않으면_형식_오류다(String output) {
        assertThatThrownBy(() -> parser.parse(output)).isInstanceOf(InvalidInterpretationException.class);
    }

    @Test
    void 너무_긴_글자는_형식_오류다() {
        String longText = "가".repeat(InterpretationParser.MAX_STRING_LENGTH + 1);
        assertThatThrownBy(() -> parser.parse(FakeLanguageModel.intent("place.search", "{\"query\":\"" + longText + "\"}")))
            .isInstanceOf(InvalidInterpretationException.class);
    }

    @Test
    void 의도는_최대_3개까지만_읽는다() {
        String intent = "{\"intent\":\"greeting\",\"confidence\":\"high\"}";
        Interpretation result = parser.parse("{\"intents\":[" + String.join(",", List.of(intent, intent, intent, intent)) + "]}");
        assertThat(result.intents()).hasSize(InterpretationParser.MAX_INTENTS);
    }

    @Test
    void 형식이_깨지면_한_번만_다시_요청하고_통과하면_결과를_쓴다() {
        FakeLanguageModel model = new FakeLanguageModel().reply("{broken", FakeLanguageModel.intent("greeting", "{}"));
        LlmBudget budget = new LlmBudget(model);

        Interpretation result = new Interpreter().interpret(budget, List.of(), "안녕", null);

        assertThat(result.intents().get(0).intent()).isEqualTo(Intent.GREETING);
        assertThat(model.calls()).isEqualTo(2);
        assertThat(budget.used()).isEqualTo(2);
    }

    @Test
    void 다시_요청해도_형식이_깨지면_이해하지_못함이다() {
        FakeLanguageModel model = new FakeLanguageModel().reply("{broken", "{\"intents\":[{\"intent\":\"evil\"}]}", "{}");
        LlmBudget budget = new LlmBudget(model);

        assertThatThrownBy(() -> new Interpreter().interpret(budget, List.of(), "안녕", null))
            .isInstanceOf(Interpreter.NotUnderstoodException.class);
        assertThat(model.calls()).isEqualTo(Interpreter.FORMAT_ATTEMPTS);
    }

    @Test
    void 모델_호출_실패는_다시_요청하지_않는다() {
        FakeLanguageModel model = new FakeLanguageModel().reply(FakeLanguageModel.FAIL, FakeLanguageModel.intent("greeting", "{}"));

        assertThatThrownBy(() -> new Interpreter().interpret(new LlmBudget(model), List.of(), "안녕", null))
            .isInstanceOf(AssistantModelException.class);
        assertThat(model.calls()).isEqualTo(1);
    }

    @Test
    void 요청당_호출_상한을_넘지_않는다() {
        FakeLanguageModel model = new FakeLanguageModel().reply("a", "b", "c", "d");
        LlmBudget budget = new LlmBudget(model);
        budget.complete(null);
        budget.complete(null);
        budget.complete(null);

        assertThatThrownBy(() -> budget.complete(null)).isInstanceOf(AssistantModelException.class);
        assertThat(model.calls()).isEqualTo(LlmBudget.MAX_CALLS_PER_REQUEST);
    }
}
