package com.tripbler.backend.translation.service;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

import java.math.BigDecimal;
import java.time.Duration;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.exchange.dto.ExchangeRateResponse;
import com.tripbler.backend.exchange.service.ExchangeService;
import com.tripbler.backend.translation.client.PhotoTranslationClient;
import com.tripbler.backend.translation.dto.PhotoTranslationRequest;
import com.tripbler.backend.translation.dto.PhotoTranslationRequest.Box;
import com.tripbler.backend.translation.dto.PhotoTranslationRequest.Paragraph;
import com.tripbler.backend.translation.dto.PhotoTranslationResponse.Price;

/** 원문에 적힌 통화를 우선하고, 통화가 적혀 있으며 금액이 확실할 때만 원화로 바꾸는지 본다. */
class PhotoTranslationCurrencyTest {

    private static final LocalDateTime FETCHED_AT = LocalDateTime.of(2026, 12, 9, 9, 0);

    private ExchangeService exchangeService;
    private KrwPriceConverter converter;
    private PhotoTranslationClient.AiPrice aiPrice;
    private PhotoTranslationService service;

    @BeforeEach
    void setUp() {
        exchangeService = mock(ExchangeService.class);
        PhotoImageInspector inspector = mock(PhotoImageInspector.class);
        when(inspector.inspect(any())).thenReturn(new PhotoImageInspector.Dimensions(1000, 800));
        converter = new KrwPriceConverter(exchangeService, Duration.ofSeconds(2));
        PhotoTranslationClient ai = (jpeg, mediaType, paragraphs, source, target) -> {
            return new PhotoTranslationClient.Result(source, List.of(new PhotoTranslationClient.Paragraph(
                "p1", null, "번역", false, null, List.of(aiPrice))));
        };
        service = new PhotoTranslationService(inspector, mock(PhotoRequestValidator.class), ai,
            new PriceExtractor(), converter, mock(AuthRateLimiter.class), new PhotoTranslationSlots(4, 1));
    }

    @AfterEach
    void tearDown() {
        converter.destroy();
    }

    private Price run(String language, String ocrText, String text, String amount, String currency,
                      boolean uncertain) {
        aiPrice = new PhotoTranslationClient.AiPrice(text, amount == null ? null : new BigDecimal(amount),
            currency, uncertain);
        var request = new PhotoTranslationRequest(language, "ko", 1000, 800,
            List.of(new Paragraph("p1", ocrText, new Box(10, 10, 100, 30))));
        return service.translate("user-1", new byte[] {1}, "image/jpeg", request).paragraphs().get(0).prices().get(0);
    }

    private void rate(String currency, String krw) {
        when(exchangeService.getRates(currency, "KRW")).thenReturn(new ExchangeRateResponse(currency,
            Map.of("KRW", new BigDecimal(krw)), LocalDate.of(2026, 12, 9), FETCHED_AT, false));
    }

    @Test
    void explicitUsdCode_confirmedAndConverted() {
        rate("USD", "1400");

        Price price = run("en", "LATTE USD 4.0", "USD 4.0", "4.0", "USD", false);

        assertTrue(price.confirmed());
        assertTrue(price.currencyExplicit());
        assertEquals("USD", price.currency());
        assertEquals(new BigDecimal("5600"), price.krwAmount());
    }

    @Test
    void explicitYenUnit_overridesAiCurrency() {
        rate("JPY", "9.29");

        Price price = run("ja", "ラーメン 500円", "500円", "500", "CNY", false);

        assertTrue(price.confirmed());
        assertTrue(price.currencyExplicit());
        assertEquals("JPY", price.currency());
        assertEquals(new BigDecimal("4645"), price.krwAmount());
    }

    @Test
    void dollarSymbolOnly_notConfirmedNotConverted() {
        Price price = run("en", "Latte $4.0", "$4.0", "4.0", "USD", false);

        assertFalse(price.confirmed());
        assertFalse(price.currencyExplicit());
        assertEquals("USD", price.currency());
        assertNull(price.krwAmount());
        verifyNoInteractions(exchangeService);
    }

    @Test
    void yenSymbolOnly_notConfirmedNotConverted() {
        Price price = run("ja", "ラーメン ¥500", "¥500", "500", "JPY", false);

        assertFalse(price.confirmed());
        assertFalse(price.currencyExplicit());
        assertNull(price.krwAmount());
        verifyNoInteractions(exchangeService);
    }

    @Test
    void noCurrencyInOriginal_aiGuessNotConfirmed() {
        Price price = run("en", "LATTE 4.0", "4.0", "4.0", "USD", false);

        assertFalse(price.confirmed());
        assertFalse(price.currencyExplicit());
        assertNull(price.krwAmount());
        verifyNoInteractions(exchangeService);
    }

    @Test
    void explicitCurrencyButUncertainAmount_notConverted() {
        Price price = run("ja", "ラーメン 500円", "500円", "500", "JPY", true);

        assertFalse(price.confirmed());
        assertTrue(price.currencyExplicit());
        assertEquals("JPY", price.currency());
        assertNull(price.krwAmount());
        verifyNoInteractions(exchangeService);
    }

    @Test
    void explicitCurrencyWithDifferentAmount_notConfirmed() {
        Price price = run("ja", "ラーメン 500円", "800円", "800", "JPY", false);

        assertFalse(price.confirmed());
        assertFalse(price.currencyExplicit());
        verifyNoInteractions(exchangeService);
    }

    @Test
    void yuanUnitOnly_notConfirmedNotConverted() {
        Price price = run("zh", "牛肉面 25元", "25元", "25", "CNY", false);

        assertFalse(price.confirmed());
        assertFalse(price.currencyExplicit());
        assertEquals("CNY", price.currency());
        assertNull(price.krwAmount());
        verifyNoInteractions(exchangeService);
    }

    @Test
    void sameAmountInDifferentCurrencies_notConfirmed() {
        Price price = run("ja", "ラーメン 500円 / Pizza $500", "$500", "500", "USD", false);

        assertFalse(price.confirmed());
        assertFalse(price.currencyExplicit());
        assertEquals("USD", price.currency());
        assertNull(price.krwAmount());
        verifyNoInteractions(exchangeService);
    }
}
