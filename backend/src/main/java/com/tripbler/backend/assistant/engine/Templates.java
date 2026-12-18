package com.tripbler.backend.assistant.engine;

import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;

import com.tripbler.backend.assistant.dto.AssistantMessageResponse.TemplateMessage;
import com.tripbler.backend.common.text.DisplayText;

/**
 * 답변 표현: 템플릿 ID와 값. 서버는 문장을 만들지 않고, 앱이 한국어 문구와 숫자 형식을 맞춘다
 * (계약: docs/assistant-api/results.md 6절). 값은 도구 결과에서만 채운다.
 */
public final class Templates {

    // 번역문 값의 키. 이 값만 방향 표시(LRM·RLM·ALM)를 남긴다.
    private static final String TRANSLATED_TEXT_KEY = "translatedText";

    // 대화 기록(LLM에 보냄)에 남기지 않는 값: 장소 이름·주소·영업시간, 번역문, 환율 값.
    private static final Set<String> PRIVATE_VALUE_KEYS = Set.of(
        "name", "address", "openingHours", TRANSLATED_TEXT_KEY, "rate", "price", "rating");

    private Templates() {
    }

    public static TemplateMessage of(String templateId) {
        return new TemplateMessage(templateId, Map.of());
    }

    /**
     * 값에 null을 넣을 수 있다(계약상 "없으면 null"). 키와 값을 번갈아 받는다.
     * 문자열 값은 화면에 그대로 보이므로 {@link DisplayText#clean}으로 정리하고, 정리 뒤 비면 null로 둔다.
     * 번역문({@code translatedText})은 {@link DisplayText#cleanKeepingDirectionMarks}로 방향 표시를 남긴다.
     */
    public static TemplateMessage of(String templateId, Object... keysAndValues) {
        if (keysAndValues.length % 2 != 0) {
            throw new IllegalArgumentException("키와 값은 짝이어야 합니다.");
        }
        Map<String, Object> values = new LinkedHashMap<>();
        for (int i = 0; i < keysAndValues.length; i += 2) {
            String key = (String) keysAndValues[i];
            values.put(key, displayValue(key, keysAndValues[i + 1]));
        }
        return new TemplateMessage(templateId, Collections.unmodifiableMap(values));
    }

    private static Object displayValue(String key, Object value) {
        if (!(value instanceof String text)) {
            return value;
        }
        String cleaned = TRANSLATED_TEXT_KEY.equals(key)
            ? DisplayText.cleanKeepingDirectionMarks(text)
            : DisplayText.clean(text);
        return cleaned.isEmpty() ? null : cleaned;
    }

    public static TemplateMessage error(String errorCode) {
        return of("error." + errorCode);
    }

    /**
     * 대화 기록에 남길 답변 요약. 템플릿 ID와 숫자·코드 같은 값만 남기고 장소 이름·번역문 등 도구 결과는 뺀다.
     * answer.text는 LLM이 쓴 답이라 그대로 남긴다.
     */
    public static String historySummary(TemplateMessage message) {
        if (message == null) {
            return "";
        }
        if ("answer.text".equals(message.templateId())) {
            Object text = message.values().get("text");
            return text == null ? "" : text.toString();
        }
        StringBuilder summary = new StringBuilder("[").append(message.templateId());
        message.values().forEach((key, value) -> {
            if (!PRIVATE_VALUE_KEYS.contains(key) && value != null && !(value instanceof Map)) {
                summary.append(' ').append(key).append('=').append(value);
            }
        });
        return summary.append(']').toString();
    }
}
