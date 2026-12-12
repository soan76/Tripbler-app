package com.tripbler.backend.translation.service;

import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.Set;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;

import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.common.ratelimit.RateLimitBucket;
import com.tripbler.backend.exchange.dto.ExchangeRateResponse;
import com.tripbler.backend.translation.client.PhotoTranslationClient;
import com.tripbler.backend.translation.dto.PhotoTranslationRequest;
import com.tripbler.backend.translation.dto.PhotoTranslationResponse;
import com.tripbler.backend.translation.dto.PhotoTranslationResponse.Price;
import com.tripbler.backend.translation.dto.PhotoTranslationResponse.TranslatedParagraph;
import com.tripbler.backend.translation.dto.PhotoTranslationResponse.TranslationSource;

/**
 * 사진 번역. 검증 → 동시 처리 자리(사용자별·전체) → 전체 호출 제한 → AI 번역(Gemini, 빠진 문단은 GPT) 순으로 처리한다.
 * AI가 끝내 번역하지 못한 문단은 응답에서 빠지고(문단 수가 줄 수 있음), 한 문단도 번역하지 못해 클라이언트가
 * 예외를 던지면 503으로 끝난다(TranslationProviderException).
 * 가격은 AI가 확실하다고 한 것만 확정(confirmed)하고 원화로 바꾼다. 로그에는 개수와 시간만 남긴다.
 * 사용자별·IP별 호출 제한은 컨트롤러 인자 해석 전에 PhotoTranslationRateLimitInterceptor가 차감한다.
 */
@Service
public class PhotoTranslationService {

    private static final Logger log = LoggerFactory.getLogger(PhotoTranslationService.class);

    private static final String GLOBAL_KEY = "*";

    private static final List<RateLimitBucket> GLOBAL_LIMITS = List.of(
        RateLimitBucket.TRANSLATION_PHOTO_GLOBAL_HOUR,
        RateLimitBucket.TRANSLATION_PHOTO_GLOBAL_DAY
    );

    private final PhotoTranslationSlots slots;
    private final PhotoImageInspector inspector;
    private final PhotoRequestValidator validator;
    private final PhotoTranslationClient client;
    private final PriceExtractor priceExtractor;
    private final KrwPriceConverter priceConverter;
    private final AuthRateLimiter rateLimiter;

    public PhotoTranslationService(
        PhotoImageInspector inspector,
        PhotoRequestValidator validator,
        PhotoTranslationClient client,
        PriceExtractor priceExtractor,
        KrwPriceConverter priceConverter,
        AuthRateLimiter rateLimiter,
        PhotoTranslationSlots slots
    ) {
        this.slots = slots;
        this.inspector = inspector;
        this.validator = validator;
        this.client = client;
        this.priceExtractor = priceExtractor;
        this.priceConverter = priceConverter;
        this.rateLimiter = rateLimiter;
    }

    public PhotoTranslationResponse translate(
        String userId,
        byte[] image,
        String mediaType,
        PhotoTranslationRequest request
    ) {
        long startedAt = System.nanoTime();

        // 사용자별·IP별 한도는 인터셉터가 이미 차감했다(검증 실패 요청도 쓴다).
        validator.validate(request, inspector.inspect(image));

        // 사진 사본이 AI 호출 동안 메모리에 머무므로 사용자별·전체 동시 처리 수를 제한한다.
        // 자리가 없으면 기다리지 않고 429로 거절하며, 거절된 요청은 전체 한도를 쓰지 않는다.
        // 자리는 어떤 경우에도 try-with-resources로 돌려준다.
        try (PhotoTranslationSlots.Permit ignored = slots.acquire(userId)) {
            // 번역 제공자 호출이 실패해도 한도는 되돌리지 않는다(/lines와 같다).
            rateLimiter.acquireKeys(globalKeys());

            return process(image, mediaType, request, startedAt);
        }
    }

    private PhotoTranslationResponse process(
        byte[] image,
        String mediaType,
        PhotoTranslationRequest request,
        long startedAt
    ) {
        String source = request.sourceLanguageCode().toLowerCase(Locale.ROOT);
        String target = request.targetLanguageCode().toLowerCase(Locale.ROOT);
        List<PhotoTranslationRequest.Paragraph> paragraphs = request.paragraphs();

        // 실패 원인은 AI 클라이언트가 이미 남겼다. 예외(503)는 그대로 올린다.
        PhotoTranslationClient.Result result = client.translate(image, mediaType, paragraphs, source, target);
        Map<String, PhotoTranslationClient.Paragraph> aiById = new HashMap<>();
        Set<String> requested = new HashSet<>();
        paragraphs.forEach(paragraph -> requested.add(paragraph.id()));

        for (PhotoTranslationClient.Paragraph each : result.paragraphs()) {
            // 모르는 ID는 버리고, 중복 ID는 처음 것만 쓴다.
            if (each != null && requested.contains(each.id())) {
                aiById.putIfAbsent(each.id(), each);
            }
        }

        String detectedSource = "auto".equals(source) && result.detectedLanguageCode() != null
            ? result.detectedLanguageCode()
            : source;

        // 환산할 통화를 모아 환율을 한 번에 조회한다. 원문에 통화가 적혀 있고 금액이 확실한 가격만 환산한다.
        Set<String> currencies = new LinkedHashSet<>();
        for (PhotoTranslationRequest.Paragraph paragraph : paragraphs) {
            PhotoTranslationClient.Paragraph ai = aiById.get(paragraph.id());
            if (ai == null || ai.prices() == null) continue;
            ai.prices().forEach(price -> confirmedCurrency(paragraph.text(), price)
                .filter(currency -> !"KRW".equals(currency))
                .ifPresent(currencies::add));
        }

        Map<String, Optional<ExchangeRateResponse>> rates =
            currencies.isEmpty() ? Map.of() : priceConverter.ratesFor(currencies);

        List<TranslatedParagraph> translated = new ArrayList<>(paragraphs.size());

        for (PhotoTranslationRequest.Paragraph paragraph : paragraphs) {
            PhotoTranslationClient.Paragraph ai = aiById.get(paragraph.id());

            if (ai != null) {
                translated.add(fromAi(paragraph, ai, rates));
            }
        }

        log.info("사진 번역 완료: paragraphs={} omitted={} elapsedMs={}", paragraphs.size(),
            paragraphs.size() - translated.size(),
            (System.nanoTime() - startedAt) / 1_000_000);

        return new PhotoTranslationResponse(detectedSource, target, List.copyOf(translated));
    }

    private TranslatedParagraph fromAi(
        PhotoTranslationRequest.Paragraph requested,
        PhotoTranslationClient.Paragraph ai,
        Map<String, Optional<ExchangeRateResponse>> rates
    ) {
        String original = ai.original() != null ? ai.original() : requested.text();
        List<Price> prices = ai.prices() == null
            ? List.of()
            : ai.prices().stream().map(price -> toAiPrice(requested.text(), price, rates)).toList();

        return new TranslatedParagraph(requested.id(), original, ai.translated(), ai.uncertain(),
            TranslationSource.AI, ai.pronunciation(), prices);
    }

    /**
     * 원문 OCR 글자([ocrText])에 적힌 통화를 AI가 고른 통화보다 우선한다. 통화가 원문에 적혀 있고(`$`·`¥` 기호만은
     * 제외) 금액이 확실할 때만 확정하고 원화로 바꾼다. 그 밖에는 AI 통화를 참고로 남기되 확정하지 않는다.
     */
    private Price toAiPrice(String ocrText, PhotoTranslationClient.AiPrice price,
                            Map<String, Optional<ExchangeRateResponse>> rates) {
        Optional<String> explicit = priceExtractor.explicitCurrency(ocrText, price.amount());
        String currency = explicit.orElse(price.currency());
        boolean currencyExplicit = explicit.isPresent();
        Optional<String> confirmed = confirmedCurrency(ocrText, price);

        if (confirmed.isEmpty()) {
            return new Price(price.text(), price.amount(), currency, false, null, null, null, false, currencyExplicit);
        }

        if ("KRW".equals(currency)) {
            return new Price(price.text(), price.amount(), "KRW", true,
                price.amount().setScale(0, RoundingMode.HALF_UP), null, null, false, true);
        }

        // confirmed는 가격이 확실한지만 뜻한다. 환율을 받지 못하면 원화 없이 확정으로 돌려준다.
        return priceConverter.convert(price.amount(), currency, rates)
            .map(krw -> new Price(price.text(), price.amount(), currency, true,
                krw.krwAmount(), krw.krwRate(), krw.fetchedAt(), krw.stale(), true))
            .orElseGet(() -> new Price(price.text(), price.amount(), currency, true,
                null, null, null, false, true));
    }

    /** 금액이 확실하고 원문에 통화가 적혀 있으면 그 통화. */
    private Optional<String> confirmedCurrency(String ocrText, PhotoTranslationClient.AiPrice price) {
        if (price.uncertain() || price.amount() == null) {
            return Optional.empty();
        }
        return priceExtractor.explicitCurrency(ocrText, price.amount());
    }

    private static List<AuthRateLimiter.Key> globalKeys() {
        List<AuthRateLimiter.Key> keys = new ArrayList<>(GLOBAL_LIMITS.size());

        for (RateLimitBucket bucket : GLOBAL_LIMITS) {
            keys.add(new AuthRateLimiter.Key(bucket, GLOBAL_KEY));
        }

        return keys;
    }
}
