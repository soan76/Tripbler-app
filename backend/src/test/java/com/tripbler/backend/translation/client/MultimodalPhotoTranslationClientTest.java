package com.tripbler.backend.translation.client;

import java.time.Duration;
import java.util.List;

import org.junit.jupiter.api.Test;

import com.tripbler.backend.common.exception.TranslationProviderException;
import com.tripbler.backend.translation.dto.PhotoTranslationRequest;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class MultimodalPhotoTranslationClientTest {
    @Test
    void onlySendsMissingParagraphToGpt() {
        var first = new PhotoTranslationRequest.Paragraph("p1", "Tea", null);
        var second = new PhotoTranslationRequest.Paragraph("p2", "Cake", null);
        var client = new MultimodalPhotoTranslationClient("", "", "", "") {
            @Override
            Result request(boolean gemini, String image, String mime,
                           List<PhotoTranslationRequest.Paragraph> paragraphs, String source, String target,
                           java.time.Duration timeout) {
                assertThat(paragraphs).containsExactlyElementsOf(gemini ? List.of(first, second) : List.of(second));
                return new Result("en", List.of(gemini
                    ? new Paragraph("p1", "Tea", "차", false, null, List.of())
                    : new Paragraph("p2", "Cake", "케이크", false, null, List.of())));
            }
        };
        assertThat(client.translate(new byte[0], "image/jpeg", List.of(first, second), "auto", "ko")
            .paragraphs()).extracting(PhotoTranslationClient.Paragraph::id).containsExactly("p1", "p2");
    }

    @Test
    void skipsGptWhenTimeBudgetIsSpentAndShortensItWhenPartlySpent() {
        var first = new PhotoTranslationRequest.Paragraph("p1", "Tea", null);
        var second = new PhotoTranslationRequest.Paragraph("p2", "Cake", null);
        var clock = new long[] {0};
        var timeouts = new java.util.ArrayList<Duration>();
        var client = new MultimodalPhotoTranslationClient("", "", "", "") {
            @Override
            long nanoTime() {
                return clock[0];
            }

            @Override
            Result request(boolean gemini, String image, String mime,
                           List<PhotoTranslationRequest.Paragraph> paragraphs, String source, String target,
                           Duration timeout) {
                timeouts.add(timeout);
                if (gemini) {
                    clock[0] += Duration.ofSeconds(35).toNanos();
                    return new Result("en", List.of(new Paragraph("p1", "Tea", "차", false, null, List.of())));
                }
                return new Result("en", List.of(new Paragraph("p2", "Cake", "케이크", false, null, List.of())));
            }
        };
        // Gemini 최대 30초, GPT 최대 30초. Gemini가 35초를 쓰면(가정) 남은 25초만 GPT에 준다.
        assertThat(client.translate(new byte[0], "image/jpeg", List.of(first, second), "auto", "ko")
            .paragraphs()).hasSize(2);
        assertThat(timeouts).containsExactly(Duration.ofSeconds(30), Duration.ofSeconds(25));

        // Gemini가 55초를 쓰면 남은 5초가 최소 시간보다 적어 GPT를 호출하지 않는다.
        clock[0] = 0;
        timeouts.clear();
        var slow = new MultimodalPhotoTranslationClient("", "", "", "") {
            @Override
            long nanoTime() {
                return clock[0];
            }

            @Override
            Result request(boolean gemini, String image, String mime,
                           List<PhotoTranslationRequest.Paragraph> paragraphs, String source, String target,
                           Duration timeout) {
                timeouts.add(timeout);
                clock[0] += Duration.ofSeconds(55).toNanos();
                return new Result("en", List.of(new Paragraph("p1", "Tea", "차", false, null, List.of())));
            }
        };
        assertThat(slow.translate(new byte[0], "image/jpeg", List.of(first, second), "auto", "ko")
            .paragraphs()).extracting(PhotoTranslationClient.Paragraph::id).containsExactly("p1");
        assertThat(timeouts).hasSize(1);
    }

    @Test
    void failureLogsProviderAndExceptionClassButNeverTheKey() {
        var logger = (ch.qos.logback.classic.Logger) org.slf4j.LoggerFactory
            .getLogger(MultimodalPhotoTranslationClient.class);
        var appender = new ch.qos.logback.core.read.ListAppender<ch.qos.logback.classic.spi.ILoggingEvent>();
        appender.start();
        logger.addAppender(appender);
        try {
            // 키는 있으나 지원하지 않는 URL 형식이 되도록 모델 이름에 공백을 넣어 예외를 만든다(실제 호출 없음).
            var client = new MultimodalPhotoTranslationClient("SECRET-KEY-VALUE", "", "bad model", "");
            var result = client.request(true, "img", "image/jpeg",
                List.of(new PhotoTranslationRequest.Paragraph("p1", "Tea", null)), "auto", "ko",
                Duration.ofSeconds(1));
            assertThat(result.paragraphs()).isEmpty();
            var noKey = new MultimodalPhotoTranslationClient("", "", "", "");
            noKey.request(false, "img", "image/jpeg",
                List.of(new PhotoTranslationRequest.Paragraph("p1", "Tea", null)), "auto", "ko",
                Duration.ofSeconds(1));
        } finally {
            logger.detachAppender(appender);
        }
        var messages = appender.list.stream().map(event -> event.getFormattedMessage()).toList();
        assertThat(messages).hasSize(2);
        assertThat(messages.get(0)).contains("provider=gemini").contains("error=IllegalArgumentException");
        assertThat(messages.get(1)).contains("provider=gpt").contains("키 없음");
        assertThat(String.join(" | ", messages)).doesNotContain("SECRET-KEY-VALUE").doesNotContain("Tea");
    }

    @Test
    void failsWhenNeitherProviderCanTranslate() {
        var client = new MultimodalPhotoTranslationClient("", "", "", "");
        var paragraphs = List.of(new PhotoTranslationRequest.Paragraph("p1", "Tea", null));
        assertThatThrownBy(() -> client.translate(new byte[0], "image/jpeg", paragraphs, "auto", "ko"))
            .isInstanceOf(TranslationProviderException.class);
    }

    @Test
    void recognizesPreservedNumbersEvenWhenWordOrderAndDigitWidthChange() {
        assertThat(MultimodalPhotoTranslationClient.numbers("Set ２ — $12.50"))
            .isEqualTo(MultimodalPhotoTranslationClient.numbers("$12.50 세트 2"));
    }

    @Test
    void detectsChangedPriceAndMissingQuantity() {
        var original = MultimodalPhotoTranslationClient.numbers("2 pieces $12.50");
        assertThat(MultimodalPhotoTranslationClient.numbers("2개 $12.05")).isNotEqualTo(original);
        assertThat(MultimodalPhotoTranslationClient.numbers("$12.50")).isNotEqualTo(original);
    }

    @Test
    void keepsLatteTranslationWhenOnlyDecimalFormattingChanges() {
        assertThat(MultimodalPhotoTranslationClient.comparableNumbers("LATTE 8 OZ 5.00"))
            .isEqualTo(MultimodalPhotoTranslationClient.comparableNumbers("라떼 8온스 5"))
            .isNotEqualTo(MultimodalPhotoTranslationClient.comparableNumbers("라떼 8온스 50"));
        assertThat(MultimodalPhotoTranslationClient.comparableNumbers("1.000"))
            .isNotEqualTo(MultimodalPhotoTranslationClient.comparableNumbers("1"));
    }

    @Test
    void keepsLatteTranslationWhenCommaDecimalFormattingChanges() {
        assertThat(MultimodalPhotoTranslationClient.comparableNumbers("LATTE 5,00"))
            .isEqualTo(MultimodalPhotoTranslationClient.comparableNumbers("라떼 5"))
            .isEqualTo(MultimodalPhotoTranslationClient.comparableNumbers("라떼 5.00"))
            .isNotEqualTo(MultimodalPhotoTranslationClient.comparableNumbers("라떼 500"));
        assertThat(MultimodalPhotoTranslationClient.comparableNumbers("1,000"))
            .isNotEqualTo(MultimodalPhotoTranslationClient.comparableNumbers("1"));
    }

    @Test
    void parseDropsEmptyTooLongAndMissingParagraphs() {
        var json = new tools.jackson.databind.json.JsonMapper();
        var tooLong = "가".repeat(AiOutputText.lengthLimit(3) + 1);
        var body = "{\"paragraphs\":["
            + "{\"id\":\"p1\",\"translated\":\"차\",\"uncertain\":false,\"prices\":[]},"
            + "{\"id\":\"p2\",\"translated\":\"\",\"uncertain\":false,\"prices\":[]},"
            + "{\"id\":\"p3\",\"translated\":\"" + tooLong + "\",\"uncertain\":false,\"prices\":[]}]}";
        var requested = List.of(
            new PhotoTranslationRequest.Paragraph("p1", "Tea", null),
            new PhotoTranslationRequest.Paragraph("p2", "Tea", null),
            new PhotoTranslationRequest.Paragraph("p3", "Tea", null),
            new PhotoTranslationRequest.Paragraph("p4", "Tea", null));
        var result = MultimodalPhotoTranslationClient.parse(json.readTree(body), requested).paragraphs();
        // 빈 번역, 길이 초과, 응답에 없는 문단은 버리고 남은 문단만 돌려준다.
        assertThat(result).extracting(PhotoTranslationClient.Paragraph::id).containsExactly("p1");
    }

    @Test
    void parseKeepsParagraphWhoseCommaDecimalWasShortened() {
        var json = new tools.jackson.databind.json.JsonMapper();
        var body = "{\"detectedLanguage\":\"fr\",\"paragraphs\":[{\"id\":\"p1\",\"original\":\"LATTE 5,00\","
            + "\"translated\":\"라떼 5\",\"uncertain\":false,\"pronunciation\":\"\",\"prices\":[]}]}";
        var requested = List.of(new PhotoTranslationRequest.Paragraph("p1", "LATTE 5,00", null));
        var kept = MultimodalPhotoTranslationClient.parse(json.readTree(body), requested).paragraphs();
        assertThat(kept).extracting(PhotoTranslationClient.Paragraph::translated).containsExactly("라떼 5");
        assertThat(kept.get(0).uncertain()).isFalse();
        // 숫자가 다르면 버리지 않고 불확실로 남긴다.
        var wrong = body.replace("라떼 5\"", "라떼 50\"");
        var flagged = MultimodalPhotoTranslationClient.parse(json.readTree(wrong), requested).paragraphs();
        assertThat(flagged).extracting(PhotoTranslationClient.Paragraph::translated).containsExactly("라떼 50");
        assertThat(flagged.get(0).uncertain()).isTrue();
    }

    @Test
    void keepsParagraphAsUncertainWhenOcrConfusedLettersAndDigits() {
        var json = new tools.jackson.databind.json.JsonMapper();
        // OCR이 8OZ를 80Z로 읽었고 AI는 사진대로 8온스로 고쳤다. 가격 4.5는 OCR에도 있지만 숫자를 믿을 수 없어 확정하지 않는다.
        var body = "{\"detectedLanguage\":\"en\",\"paragraphs\":[{\"id\":\"p5\",\"original\":\"LATTE 8OZ 4.5\","
            + "\"translated\":\"라떼 8온스 4.5\",\"uncertain\":false,\"pronunciation\":\"\",\"prices\":["
            + "{\"text\":\"4.5\",\"amount\":\"4.5\",\"currency\":\"USD\",\"uncertain\":false}]}]}";
        var requested = List.of(new PhotoTranslationRequest.Paragraph("p5", "LATTE 80Z 4.5", null));
        var result = MultimodalPhotoTranslationClient.parse(json.readTree(body), requested).paragraphs();
        assertThat(result).extracting(PhotoTranslationClient.Paragraph::translated).containsExactly("라떼 8온스 4.5");
        assertThat(result.get(0).uncertain()).isTrue();
        assertThat(result.get(0).prices()).singleElement().satisfies(price -> assertThat(price.uncertain()).isTrue());
    }

    private static List<PhotoTranslationClient.AiPrice> pricesFor(String ocr, String amount) {
        var json = new tools.jackson.databind.json.JsonMapper();
        var body = "{\"detectedLanguage\":\"en\",\"paragraphs\":[{\"id\":\"p1\",\"original\":\"x\","
            + "\"translated\":\"" + ocr + "\",\"uncertain\":false,\"pronunciation\":\"\","
            + "\"prices\":[{\"text\":\"p\",\"amount\":\"" + amount + "\",\"currency\":\"USD\","
            + "\"uncertain\":false}]}]}";
        var requested = List.of(new PhotoTranslationRequest.Paragraph("p1", ocr, null));
        return MultimodalPhotoTranslationClient.parse(json.readTree(body), requested).paragraphs().get(0).prices();
    }

    @Test
    void confirmsOnlyAmountsPresentInOcrText() {
        assertThat(pricesFor("Tea $12.50", "12.50").get(0).uncertain()).isFalse();
        assertThat(pricesFor("Tea $12.50", "12.5").get(0).uncertain()).isFalse();
        assertThat(pricesFor("Tea $1,200", "1200").get(0).uncertain()).isFalse();
        assertThat(pricesFor("Tea $12.50", "99.00").get(0).uncertain()).isTrue();
        assertThat(pricesFor("Tea $12.50", "99.00").get(0).amount()).isNotNull();
    }

    @Test
    void rejectsAmountsThatDifferInMagnitudeFromOcr() {
        assertThat(pricesFor("Tea 12.50", "1250").get(0).uncertain()).isTrue();
        assertThat(pricesFor("Tea 1,25", "125").get(0).uncertain()).isTrue();
        assertThat(pricesFor("Tea 12.50", "125").get(0).uncertain()).isTrue();
    }

    @Test
    void acceptsEquivalentThousandsAndDecimalForms() {
        assertThat(pricesFor("Tea 1,200", "1200").get(0).uncertain()).isFalse();
        assertThat(pricesFor("Tea 12,50", "12.5").get(0).uncertain()).isFalse();
        assertThat(pricesFor("Tea 1.250,00", "1250").get(0).uncertain()).isFalse();
        assertThat(pricesFor("Tea 1,200,000", "1200000").get(0).uncertain()).isFalse();
        // 모호한 단일 1,250은 1250과 1.25 모두 허용한다.
        assertThat(pricesFor("Tea 1,250", "1250").get(0).uncertain()).isFalse();
        assertThat(pricesFor("Tea 1.250", "1.25").get(0).uncertain()).isFalse();
        assertThat(pricesFor("Tea 1,250", "125").get(0).uncertain()).isTrue();
    }
}
