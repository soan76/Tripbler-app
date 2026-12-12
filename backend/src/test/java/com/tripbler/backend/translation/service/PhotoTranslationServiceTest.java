package com.tripbler.backend.translation.service;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.Mockito.*;

import java.math.BigDecimal;
import java.time.Duration;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.exception.TranslationProviderException;
import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.exchange.dto.ExchangeRateResponse;
import com.tripbler.backend.exchange.service.ExchangeService;
import com.tripbler.backend.translation.client.PhotoTranslationClient;
import com.tripbler.backend.translation.dto.PhotoTranslationRequest;
import com.tripbler.backend.translation.dto.PhotoTranslationRequest.Box;
import com.tripbler.backend.translation.dto.PhotoTranslationRequest.Paragraph;
import com.tripbler.backend.translation.dto.PhotoTranslationResponse;
import com.tripbler.backend.translation.dto.PhotoTranslationResponse.TranslatedParagraph;
import com.tripbler.backend.translation.dto.PhotoTranslationResponse.TranslationSource;

/** AI, 환율, 사진 검사는 대역으로 대신한다. */
class PhotoTranslationServiceTest {

    private static final byte[] IMAGE = new byte[] {1, 2, 3};
    private static final LocalDateTime FETCHED_AT = LocalDateTime.of(2026, 11, 22, 9, 30);

    private static final class FakeAi implements PhotoTranslationClient {
        int calls;
        Result result;
        RuntimeException failure;

        @Override
        public Result translate(byte[] jpeg, String mediaType, List<PhotoTranslationRequest.Paragraph> paragraphs,
            String source, String target) {
            calls++;
            if (failure != null) throw failure;
            return result;
        }
    }

    private FakeAi ai;
    private ExchangeService exchangeService;
    private AuthRateLimiter rateLimiter;
    private PhotoImageInspector inspector;
    private PhotoRequestValidator validator;
    private KrwPriceConverter converter;
    private PhotoTranslationService service;

    @BeforeEach
    void setUp() {
        ai = new FakeAi();
        exchangeService = mock(ExchangeService.class);
        rateLimiter = mock(AuthRateLimiter.class);
        inspector = mock(PhotoImageInspector.class);
        validator = mock(PhotoRequestValidator.class);
        when(inspector.inspect(any())).thenReturn(new PhotoImageInspector.Dimensions(1000, 800));
        converter = new KrwPriceConverter(exchangeService, Duration.ofSeconds(2));
        service = new PhotoTranslationService(inspector, validator, ai, new PriceExtractor(), converter,
            rateLimiter, new PhotoTranslationSlots(4, 1));
    }

    @AfterEach
    void tearDown() {
        converter.destroy();
    }

    private static Paragraph paragraph(String id, String text) {
        return new Paragraph(id, text, new Box(10, 10, 100, 30));
    }

    private static PhotoTranslationRequest request(Paragraph... paragraphs) {
        return new PhotoTranslationRequest("ja", "ko", 1000, 800, List.of(paragraphs));
    }

    private static PhotoTranslationClient.Paragraph aiParagraph(String id, String original, String translated) {
        return new PhotoTranslationClient.Paragraph(id, original, translated, false, "발음", List.of());
    }

    private static PhotoTranslationClient.Paragraph aiParagraph(String id, PhotoTranslationClient.AiPrice price) {
        return new PhotoTranslationClient.Paragraph(id, "원문", "번역", false, "발음", List.of(price));
    }

    private void aiReturns(PhotoTranslationClient.Paragraph... paragraphs) {
        ai.result = new PhotoTranslationClient.Result("ja", List.of(paragraphs));
    }

    private PhotoTranslationResponse run(PhotoTranslationRequest request) {
        return service.translate("user-1", IMAGE, "image/jpeg", request);
    }

    @Test
    void allParagraphsFromAi_markedAi() {
        aiReturns(aiParagraph("p1", "ラーメン", "라면"), aiParagraph("p2", "餃子", "교자"));

        PhotoTranslationResponse response = run(request(paragraph("p1", "ラ-メン"), paragraph("p2", "餃子")));

        assertEquals("ja", response.sourceLanguageCode());
        assertEquals("ko", response.targetLanguageCode());
        TranslatedParagraph first = response.paragraphs().get(0);
        assertEquals("ラーメン", first.original()); // AI가 고친 원문
        assertEquals("라면", first.translated());
        assertEquals("발음", first.pronunciation());
        assertEquals(TranslationSource.AI, first.translationSource());
    }

    @Test
    void nullOriginalFromAi_usesRequestText() {
        aiReturns(aiParagraph("p1", null, "라면"));

        assertEquals("ラ-メン", run(request(paragraph("p1", "ラ-メン"))).paragraphs().get(0).original());
    }

    @Test
    void unknownAndDuplicateIdsFromAi_ignored() {
        aiReturns(aiParagraph("p9", "x", "모르는 ID"), aiParagraph("p1", "a", "첫째"), aiParagraph("p1", "a", "둘째"));

        PhotoTranslationResponse response = run(request(paragraph("p1", "a")));

        assertEquals(1, response.paragraphs().size());
        assertEquals("첫째", response.paragraphs().get(0).translated());
    }

    @Test
    void uncertainParagraph_keepsMarkerText() {
        aiReturns(new PhotoTranslationClient.Paragraph("p1", "???", PhotoTranslationResponse.UNREADABLE_MARKER,
            true, null, List.of()));

        TranslatedParagraph paragraph = run(request(paragraph("p1", "???"))).paragraphs().get(0);

        assertEquals(PhotoTranslationResponse.UNREADABLE_MARKER, paragraph.translated());
        assertTrue(paragraph.uncertain());
    }

    @Test
    void correctedOriginalWithMarker_returnedAsOriginal() {
        String corrected = "ラーメン " + PhotoTranslationResponse.UNREADABLE_MARKER;
        aiReturns(new PhotoTranslationClient.Paragraph("p1", corrected,
            "라멘 " + PhotoTranslationResponse.UNREADABLE_MARKER, true, null, List.of()));

        TranslatedParagraph paragraph = run(request(paragraph("p1", "ラ-メン 9?0"))).paragraphs().get(0);

        assertEquals(corrected, paragraph.original());
        assertEquals(TranslationSource.AI, paragraph.translationSource());
        assertTrue(paragraph.uncertain());
    }

    @Test
    void confirmedPrice_hasKrw() {
        when(exchangeService.getRates("JPY", "KRW")).thenReturn(new ExchangeRateResponse("JPY",
            Map.of("KRW", new BigDecimal("9.29")), LocalDate.of(2026, 11, 21), FETCHED_AT, false));
        aiReturns(aiParagraph("p1", new PhotoTranslationClient.AiPrice("980円", new BigDecimal("980"), "JPY", false)));

        PhotoTranslationResponse.Price price = run(request(paragraph("p1", "980円"))).paragraphs().get(0).prices().get(0);

        assertTrue(price.confirmed());
        assertEquals(new BigDecimal("9104"), price.krwAmount());
        assertEquals(new BigDecimal("9.29"), price.krwRate());
        assertEquals(FETCHED_AT, price.rateFetchedAt());
    }

    @Test
    void confirmedPrice_rateUnavailable_confirmedWithoutKrw() {
        when(exchangeService.getRates("JPY", "KRW")).thenThrow(new TranslationProviderException());
        aiReturns(aiParagraph("p1", new PhotoTranslationClient.AiPrice("980円", new BigDecimal("980"), "JPY", false)));

        PhotoTranslationResponse.Price price = run(request(paragraph("p1", "980円"))).paragraphs().get(0).prices().get(0);

        assertTrue(price.confirmed());
        assertNull(price.krwAmount());
        assertNull(price.krwRate());
        assertNull(price.rateFetchedAt());
    }

    @Test
    void krwPrice_confirmedWithoutRateLookup() {
        aiReturns(aiParagraph("p1", new PhotoTranslationClient.AiPrice("5,000원", new BigDecimal("5000"), "KRW", false)));

        PhotoTranslationResponse.Price price = run(request(paragraph("p1", "5,000원"))).paragraphs().get(0).prices().get(0);

        assertTrue(price.confirmed());
        assertEquals(new BigDecimal("5000"), price.krwAmount());
        verifyNoInteractions(exchangeService);
    }

    @Test
    void uncertainPrice_notConfirmedNoKrw() {
        aiReturns(aiParagraph("p1", new PhotoTranslationClient.AiPrice("980円", new BigDecimal("980"), "JPY", true)));

        PhotoTranslationResponse.Price price = run(request(paragraph("p1", "980円"))).paragraphs().get(0).prices().get(0);

        assertFalse(price.confirmed());
        assertNull(price.krwAmount());
        verifyNoInteractions(exchangeService);
    }

    @Test
    void unknownCurrencyPrice_notConfirmed() {
        aiReturns(aiParagraph("p1", new PhotoTranslationClient.AiPrice("980", new BigDecimal("980"), null, false)));

        PhotoTranslationResponse.Price price = run(request(paragraph("p1", "980"))).paragraphs().get(0).prices().get(0);

        assertFalse(price.confirmed());
        assertNull(price.krwAmount());
    }

    @Test
    void unrecognizedCurrencyCode_notConfirmed() {
        aiReturns(aiParagraph("p1", new PhotoTranslationClient.AiPrice("980 XYZ", new BigDecimal("980"), "XYZ", false)));

        PhotoTranslationResponse.Price price = run(request(paragraph("p1", "980 XYZ"))).paragraphs().get(0).prices().get(0);

        assertFalse(price.confirmed());
        assertNull(price.krwAmount());
        verifyNoInteractions(exchangeService);
    }

    @Test
    void validationFailure_consumesNoGlobalLimit() {
        doThrow(new BusinessException(ErrorCode.INVALID_REQUEST, "사진 크기가 요청한 크기와 다릅니다."))
            .when(validator).validate(any(), any());

        assertThrows(BusinessException.class, () -> run(request(paragraph("p1", "a"))));

        // 사용자·IP 한도는 인터셉터가 차감하고, 서비스는 검증을 통과한 뒤에만 전체 한도를 차감한다.
        verifyNoInteractions(rateLimiter);
        assertEquals(0, ai.calls);
    }

    @Test
    void rateLimitExceeded_throws429BeforeCallingAi() {
        doThrow(new TooManyRequestsException(30)).when(rateLimiter).acquireKeys(anyList());

        assertThrows(TooManyRequestsException.class, () -> run(request(paragraph("p1", "a"))));

        assertEquals(0, ai.calls);
    }

    @Test
    void responseOrderFollowsRequest() {
        aiReturns(aiParagraph("p3", "c", "3"), aiParagraph("p1", "a", "1"), aiParagraph("p2", "b", "2"));

        PhotoTranslationResponse response = run(request(paragraph("p1", "a"), paragraph("p2", "b"), paragraph("p3", "c")));

        assertEquals(List.of("p1", "p2", "p3"), response.paragraphs().stream().map(TranslatedParagraph::id).toList());
    }

    @Test
    void missingParagraphFromAi_droppedWithoutFallback() {
        ai.result = new PhotoTranslationClient.Result("ja", List.of(aiParagraph("p2", "b", "2")));

        PhotoTranslationResponse response = run(request(paragraph("p1", "a"), paragraph("p2", "b")));

        assertEquals(List.of("p2"), response.paragraphs().stream().map(TranslatedParagraph::id).toList());
    }

    /**
     * 실제 Gemini/GPT 클라이언트는 전체 실패 시 예외를 던지므로 빈 결과는 보통 오지 않는다.
     * 이 테스트는 서비스가 빈 결과를 받았을 때의 방어 동작(빈 응답)을 본다.
     */
    @Test
    void aiReturnsNothing_emptyParagraphs() {
        ai.result = new PhotoTranslationClient.Result(null, List.of());

        PhotoTranslationResponse response = run(request(paragraph("p1", "a")));

        assertTrue(response.paragraphs().isEmpty());
    }

    @Test
    void aiFailure_throws503() {
        ai.failure = new TranslationProviderException();

        assertThrows(TranslationProviderException.class, () -> run(request(paragraph("p1", "a"))));
    }
}
