package com.tripbler.backend.translation.dto;

public record TranslationResponse(
    String sourceLanguageCode,
    String targetLanguageCode,
    String translatedText,

    // 실제로 번역한 모델. 원본과 대상 언어가 같아 번역하지 않았으면 null이다.
    TranslationModel usedModel
) {
}