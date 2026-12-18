package com.tripbler.backend.assistant.normalize;

import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.Set;

import com.tripbler.backend.assistant.interpret.Interpretation.Slot;

/** 언어 이름(한국어·영어)이나 코드를 번역 API가 받는 언어 코드로 바꾼다. 목록 밖이면 지원하지 않는 언어다. */
public final class LanguageNormalizer {

    private static final Map<String, String> NAMES = buildNames();

    private static final Set<String> CODES = Set.copyOf(NAMES.values());

    private LanguageNormalizer() {
    }

    public static Optional<String> resolve(Slot slot) {
        if (slot == null) {
            return Optional.empty();
        }
        Optional<String> fromText = lookup(slot.text());
        return fromText.isPresent() ? fromText : lookup(slot.value());
    }

    private static Optional<String> lookup(String raw) {
        if (raw == null || raw.isBlank()) {
            return Optional.empty();
        }
        String key = raw.strip().toLowerCase(Locale.ROOT)
            .replaceAll("(로|으로)$", "")
            .replaceAll("\\s+", "");
        String code = NAMES.get(key);
        if (code != null) {
            return Optional.of(code);
        }
        return CODES.contains(key) ? Optional.of(key) : Optional.empty();
    }

    private static Map<String, String> buildNames() {
        Map<String, String> names = new LinkedHashMap<>();
        names.put("한국어", "ko");
        names.put("한국말", "ko");
        names.put("korean", "ko");
        names.put("영어", "en");
        names.put("english", "en");
        names.put("일본어", "ja");
        names.put("일어", "ja");
        names.put("japanese", "ja");
        names.put("중국어", "zh");
        names.put("chinese", "zh");
        names.put("프랑스어", "fr");
        names.put("불어", "fr");
        names.put("french", "fr");
        names.put("독일어", "de");
        names.put("german", "de");
        names.put("스페인어", "es");
        names.put("spanish", "es");
        names.put("이탈리아어", "it");
        names.put("italian", "it");
        names.put("포르투갈어", "pt");
        names.put("러시아어", "ru");
        names.put("태국어", "th");
        names.put("thai", "th");
        names.put("베트남어", "vi");
        names.put("vietnamese", "vi");
        names.put("인도네시아어", "id");
        names.put("말레이어", "ms");
        names.put("터키어", "tr");
        names.put("아랍어", "ar");
        names.put("힌디어", "hi");
        names.put("네덜란드어", "nl");
        names.put("필리핀어", "tl");
        names.put("타갈로그어", "tl");
        return Map.copyOf(names);
    }
}
