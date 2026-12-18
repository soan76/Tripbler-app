package com.tripbler.backend.assistant.interpret;

import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * LLM에 요청하는 해석 출력의 JSON 스키마. {@link InterpretationParser}가 같은 형식을 다시 검사한다.
 * 선택 필드는 required에 넣지 않아 생략할 수 있다. 단 intents[].slots는 필수다: 가벼운 모델은 생략할 수 있는
 * 객체를 통째로 빼는 경향이 있어, 빠지면 "근처 카페"의 카페 같은 값을 잃는다(실측 2026-12-17).
 */
final class InterpretationSchema {

    static final List<String> PLACE_REF_TYPES = List.of("ordinal", "selected", "earlier");
    static final List<String> DETAIL_FIELDS = List.of("hours", "address", "rating", "all");
    static final List<String> PENDING_REPLIES = List.of("answer", "accept", "decline", "newRequest");

    static final Map<String, Object> SCHEMA = buildSchema();

    private InterpretationSchema() {
    }

    private static Map<String, Object> buildSchema() {
        Map<String, Object> slot = object(Map.of(
            "text", Map.of("type", "string"),
            "value", Map.of("type", "string")), List.of());

        Map<String, Object> slots = new LinkedHashMap<>();
        slots.put("query", Map.of("type", "string"));
        slots.put("region", Map.of("type", "string"));
        slots.put("placeType", Map.of("type", "string"));
        slots.put("place", object(Map.of(
            "type", Map.of("type", "string", "enum", PLACE_REF_TYPES),
            "index", Map.of("type", "integer"),
            "hint", Map.of("type", "string")), List.of("type")));
        slots.put("detailField", Map.of("type", "string", "enum", DETAIL_FIELDS));
        slots.put("amount", slot);
        slots.put("fromCurrency", slot);
        slots.put("toCurrency", slot);
        slots.put("currency", slot);
        slots.put("coin", slot);
        slots.put("cryptoCurrency", slot);
        slots.put("text", Map.of("type", "string"));
        slots.put("targetLanguage", slot);
        slots.put("screen", Map.of("type", "string"));
        slots.put("radiusMeters", Map.of("type", "integer"));
        slots.put("walkingMinutes", Map.of("type", "integer"));
        slots.put("usePrevious", Map.of("type", "boolean"));
        slots.put("usePreviousAnswer", Map.of("type", "boolean"));

        List<String> intentIds = Arrays.stream(Interpretation.Intent.values()).map(Interpretation.Intent::id).toList();
        List<String> unsupportedKinds = Arrays.stream(Interpretation.UnsupportedKind.values())
            .map(Interpretation.UnsupportedKind::id).toList();

        Map<String, Object> intent = object(Map.of(
            "intent", Map.of("type", "string", "enum", intentIds),
            "confidence", Map.of("type", "string", "enum", List.of("high", "low")),
            "slots", object(slots, List.of())), List.of("intent", "confidence", "slots"));

        return object(Map.of(
            "intents", Map.of("type", "array", "items", intent),
            "unsupported", object(Map.of(
                "kind", Map.of("type", "string", "enum", unsupportedKinds),
                "text", Map.of("type", "string"),
                "screen", Map.of("type", "string")), List.of("kind")),
            "pendingReply", Map.of("type", "string", "enum", PENDING_REPLIES)), List.of("intents"));
    }

    private static Map<String, Object> object(Map<String, Object> properties, List<String> required) {
        Map<String, Object> schema = new LinkedHashMap<>();
        schema.put("type", "object");
        schema.put("properties", properties);
        schema.put("required", required);
        return schema;
    }
}
