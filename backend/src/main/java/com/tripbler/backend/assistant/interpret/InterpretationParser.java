package com.tripbler.backend.assistant.interpret;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

import com.tripbler.backend.assistant.interpret.Interpretation.Confidence;
import com.tripbler.backend.assistant.interpret.Interpretation.Intent;
import com.tripbler.backend.assistant.interpret.Interpretation.IntentCall;
import com.tripbler.backend.assistant.interpret.Interpretation.PendingReply;
import com.tripbler.backend.assistant.interpret.Interpretation.PlaceRef;
import com.tripbler.backend.assistant.interpret.Interpretation.Slot;
import com.tripbler.backend.assistant.interpret.Interpretation.Slots;
import com.tripbler.backend.assistant.interpret.Interpretation.Unsupported;
import com.tripbler.backend.assistant.interpret.Interpretation.UnsupportedKind;

import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * LLM 출력 글자를 {@link Interpretation}으로 읽는다. 형식이 맞지 않으면 {@link InvalidInterpretationException}.
 *
 * <p>허용 목록 밖의 의도·종류, 잘못된 타입, 너무 긴 글자는 모두 형식 오류다. 매개변수 값의 의미 검증은 정규화 단계가 한다.
 */
public final class InterpretationParser {

    // 복합 요청은 1단계에서 첫 의도만 실행하고 하나만 이어서 할지 묻는다. 그 이상은 버린다.
    static final int MAX_INTENTS = 3;
    static final int MAX_STRING_LENGTH = 500;

    private final JsonMapper json = new JsonMapper();

    public Interpretation parse(String output) {
        JsonNode root;
        try {
            root = json.readTree(output == null ? "" : output);
        } catch (JacksonException exception) {
            throw new InvalidInterpretationException("not-json");
        }
        if (root == null || !root.isObject()) {
            throw new InvalidInterpretationException("not-object");
        }

        JsonNode intentsNode = root.get("intents");
        if (intentsNode == null || !intentsNode.isArray()) {
            throw new InvalidInterpretationException("intents");
        }

        List<IntentCall> intents = new ArrayList<>();
        for (JsonNode node : intentsNode) {
            if (intents.size() == MAX_INTENTS) {
                break;
            }
            intents.add(intentCall(node));
        }

        Unsupported unsupported = unsupported(root.get("unsupported"));
        PendingReply pendingReply = pendingReply(root.get("pendingReply"));

        if (intents.isEmpty() && unsupported == null && pendingReply == null) {
            throw new InvalidInterpretationException("empty");
        }

        return new Interpretation(intents, unsupported, pendingReply);
    }

    private IntentCall intentCall(JsonNode node) {
        if (!node.isObject()) {
            throw new InvalidInterpretationException("intent-shape");
        }
        Intent intent = Intent.fromId(requiredString(node, "intent"))
            .orElseThrow(() -> new InvalidInterpretationException("intent-unknown"));
        Confidence confidence = switch (requiredString(node, "confidence")) {
            case "high" -> Confidence.HIGH;
            case "low" -> Confidence.LOW;
            default -> throw new InvalidInterpretationException("confidence");
        };
        return new IntentCall(intent, confidence, slots(node.get("slots")));
    }

    private Slots slots(JsonNode node) {
        if (isAbsent(node)) {
            return Slots.EMPTY;
        }
        if (!node.isObject()) {
            throw new InvalidInterpretationException("slots-shape");
        }
        return new Slots(
            optionalString(node, "query"),
            optionalString(node, "region"),
            optionalString(node, "placeType"),
            placeRef(node.get("place")),
            enumString(node, "detailField", InterpretationSchema.DETAIL_FIELDS),
            slot(node.get("amount")),
            slot(node.get("fromCurrency")),
            slot(node.get("toCurrency")),
            slot(node.get("currency")),
            slot(node.get("coin")),
            slot(node.get("cryptoCurrency")),
            optionalString(node, "text"),
            slot(node.get("targetLanguage")),
            optionalString(node, "screen"),
            optionalInteger(node, "radiusMeters"),
            optionalInteger(node, "walkingMinutes"),
            optionalBoolean(node, "usePrevious"),
            optionalBoolean(node, "usePreviousAnswer"));
    }

    private PlaceRef placeRef(JsonNode node) {
        if (isAbsent(node)) {
            return null;
        }
        if (!node.isObject()) {
            throw new InvalidInterpretationException("place-shape");
        }
        String type = enumString(node, "type", InterpretationSchema.PLACE_REF_TYPES);
        if (type == null) {
            throw new InvalidInterpretationException("place-type");
        }
        return new PlaceRef(type, optionalInteger(node, "index"), optionalString(node, "hint"));
    }

    private Slot slot(JsonNode node) {
        if (isAbsent(node)) {
            return null;
        }
        if (node.isString() || node.isNumber()) {
            // 모델이 {text, value} 대신 값만 낸 경우: 원문과 값을 같게 본다.
            String value = limited(node.asText());
            return new Slot(value, value);
        }
        if (!node.isObject()) {
            throw new InvalidInterpretationException("slot-shape");
        }
        String text = optionalString(node, "text");
        JsonNode valueNode = node.get("value");
        String value = isAbsent(valueNode) ? null
            : valueNode.isString() || valueNode.isNumber() ? limited(valueNode.asText()) : invalid("slot-value");
        Slot slot = new Slot(text, value);
        return slot.isEmpty() ? null : slot;
    }

    private UnsupportedKind unsupportedKind(JsonNode node) {
        return UnsupportedKind.fromId(requiredString(node, "kind"))
            .orElseThrow(() -> new InvalidInterpretationException("unsupported-kind"));
    }

    private Unsupported unsupported(JsonNode node) {
        if (isAbsent(node)) {
            return null;
        }
        if (!node.isObject()) {
            throw new InvalidInterpretationException("unsupported-shape");
        }
        return new Unsupported(unsupportedKind(node), optionalString(node, "text"), optionalString(node, "screen"));
    }

    private PendingReply pendingReply(JsonNode node) {
        if (isAbsent(node)) {
            return null;
        }
        if (!node.isString()) {
            throw new InvalidInterpretationException("pending-reply");
        }
        return switch (node.asText()) {
            case "answer" -> PendingReply.ANSWER;
            case "accept" -> PendingReply.ACCEPT;
            case "decline" -> PendingReply.DECLINE;
            case "newRequest" -> PendingReply.NEW_REQUEST;
            default -> throw new InvalidInterpretationException("pending-reply");
        };
    }

    private String requiredString(JsonNode node, String field) {
        String value = optionalString(node, field);
        if (value == null) {
            throw new InvalidInterpretationException("missing-" + field);
        }
        return value;
    }

    private String optionalString(JsonNode node, String field) {
        JsonNode value = node.get(field);
        if (isAbsent(value)) {
            return null;
        }
        if (!value.isString()) {
            throw new InvalidInterpretationException("type-" + field);
        }
        String text = value.asText().strip();
        return text.isEmpty() ? null : limited(text);
    }

    private String enumString(JsonNode node, String field, List<String> allowed) {
        String value = optionalString(node, field);
        if (value == null) {
            return null;
        }
        String lower = value.toLowerCase(Locale.ROOT);
        if (!allowed.contains(lower)) {
            throw new InvalidInterpretationException("enum-" + field);
        }
        return lower;
    }

    private Integer optionalInteger(JsonNode node, String field) {
        JsonNode value = node.get(field);
        if (isAbsent(value)) {
            return null;
        }
        if (!value.isIntegralNumber() || !value.canConvertToInt()) {
            throw new InvalidInterpretationException("type-" + field);
        }
        return value.intValue();
    }

    private boolean optionalBoolean(JsonNode node, String field) {
        JsonNode value = node.get(field);
        if (isAbsent(value)) {
            return false;
        }
        if (!value.isBoolean()) {
            throw new InvalidInterpretationException("type-" + field);
        }
        return value.booleanValue();
    }

    private static boolean isAbsent(JsonNode node) {
        return node == null || node.isNull() || node.isMissingNode();
    }

    private static String limited(String text) {
        if (text.length() > MAX_STRING_LENGTH) {
            throw new InvalidInterpretationException("too-long");
        }
        return text;
    }

    private static String invalid(String reason) {
        throw new InvalidInterpretationException(reason);
    }

    /** 해석 출력이 형식에 맞지 않는다. 원인 이름만 담고 출력 글자는 담지 않는다. */
    public static final class InvalidInterpretationException extends RuntimeException {
        public InvalidInterpretationException(String reason) {
            super(reason);
        }
    }
}
