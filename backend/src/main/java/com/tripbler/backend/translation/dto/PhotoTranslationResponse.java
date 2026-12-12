package com.tripbler.backend.translation.dto;

import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.List;

/** 사진 번역 응답. 성공한 문단은 요청 순서와 ID를 유지하고, 번역하지 못한 문단은 생략할 수 있다. */
public record PhotoTranslationResponse(
    String sourceLanguageCode,
    String targetLanguageCode,
    List<TranslatedParagraph> paragraphs
) {

    /** 사진에서 글자를 읽을 수 없을 때 번역문 자리에 넣는 표시. */
    public static final String UNREADABLE_MARKER = "[읽을 수 없음]";

    public enum TranslationSource {
        AI,
        OCR_TEXT
    }

    public record TranslatedParagraph(
        String id,
        String original,
        String translated,
        boolean uncertain,
        TranslationSource translationSource,
        String pronunciation,
        List<Price> prices
    ) {
    }

    /**
     * @param currencyExplicit 원문 OCR 글자에 이 금액의 통화가 코드(USD)나 단위(円·원)로 적혀 있는지.
     *                         `$`·`¥` 기호만 있거나 AI·언어로 짐작한 통화면 false다.
     */
    public record Price(
        String text,
        BigDecimal amount,
        String currency,
        boolean confirmed,
        BigDecimal krwAmount,
        BigDecimal krwRate,
        LocalDateTime rateFetchedAt,
        boolean rateStale,
        boolean currencyExplicit
    ) {
    }
}
