package com.tripbler.backend.assistant.interpret;

import java.util.List;
import java.util.Optional;

/**
 * LLM 해석 결과. 형식 검사({@link InterpretationParser})를 통과한 값이지만 매개변수는 아직 정규화·검증 전이다.
 *
 * @param intents 순서대로의 의도(복합 요청이면 여럿). 지원하지 않는 요청만 있으면 비어 있다.
 * @param unsupported 할 수 없는 요청이면 그 종류
 * @param pendingReply 묻고 있는 질문에 대한 반응. 질문이 없으면 null
 */
public record Interpretation(
    List<IntentCall> intents,
    Unsupported unsupported,
    PendingReply pendingReply
) {

    public Interpretation {
        intents = List.copyOf(intents);
    }

    public enum Intent {
        PLACE_SEARCH("place.search"),
        PLACE_NEARBY("place.nearby"),
        PLACE_DETAIL("place.detail"),
        EXCHANGE_CONVERT("exchange.convert"),
        EXCHANGE_RATE("exchange.rate"),
        CRYPTO_PRICE("crypto.price"),
        TRANSLATE_TEXT("translate.text"),
        APP_OPEN("app.open"),
        GENERAL_QUESTION("general.question"),
        GREETING("greeting");

        private final String id;

        Intent(String id) {
            this.id = id;
        }

        public String id() {
            return id;
        }

        public static Optional<Intent> fromId(String id) {
            for (Intent intent : values()) {
                if (intent.id.equals(id)) {
                    return Optional.of(intent);
                }
            }
            return Optional.empty();
        }
    }

    public enum Confidence { HIGH, LOW }

    public enum UnsupportedKind {
        OUT_OF_SCOPE("outOfScope"),
        REALTIME("realtime"),
        NOT_YET("notYet"),
        REFUSED("refused");

        private final String id;

        UnsupportedKind(String id) {
            this.id = id;
        }

        public String id() {
            return id;
        }

        public static Optional<UnsupportedKind> fromId(String id) {
            for (UnsupportedKind kind : values()) {
                if (kind.id.equals(id)) {
                    return Optional.of(kind);
                }
            }
            return Optional.empty();
        }
    }

    /** answer: 빈칸을 채우는 답, accept·decline: 제안에 대한 수락·거절, newRequest: 질문과 상관없는 새 요청. */
    public enum PendingReply { ANSWER, ACCEPT, DECLINE, NEW_REQUEST }

    /** @param screen 대신 열어 줄 수 있는 화면 이름(검증 전). 없으면 null */
    public record Unsupported(UnsupportedKind kind, String text, String screen) {
    }

    public record IntentCall(Intent intent, Confidence confidence, Slots slots) {
    }

    /** 원문과 LLM이 읽은 값. 서버는 value를 그대로 믿지 않는다. */
    public record Slot(String text, String value) {
        public boolean isEmpty() {
            return (text == null || text.isBlank()) && (value == null || value.isBlank());
        }
    }

    /** 장소 참조. 실제 장소 ID는 서버가 실행 상태와 화면 목록에서 찾는다. */
    public record PlaceRef(String type, Integer index, String hint) {
    }

    /**
     * 의도별 매개변수. 모두 선택이며 빈 값은 null이다.
     *
     * @param usePrevious "그럼 5만 엔은?"처럼 직전 실행을 바꿔 다시 하는 요청
     * @param usePreviousAnswer "그거 일본어로"처럼 직전 답변·번역문을 가리킴
     */
    public record Slots(
        String query,
        String region,
        String placeType,
        PlaceRef place,
        String detailField,
        Slot amount,
        Slot fromCurrency,
        Slot toCurrency,
        Slot currency,
        Slot coin,
        Slot cryptoCurrency,
        String text,
        Slot targetLanguage,
        String screen,
        Integer radiusMeters,
        Integer walkingMinutes,
        boolean usePrevious,
        boolean usePreviousAnswer
    ) {

        public static final Slots EMPTY = new Slots(null, null, null, null, null, null, null, null, null, null,
            null, null, null, null, null, null, false, false);

        public static Slots screenOnly(String screen) {
            return new Slots(null, null, null, null, null, null, null, null, null, null, null, null, null, screen,
                null, null, false, false);
        }

        public static Slots amountOnly(String amount) {
            return new Slots(null, null, null, null, null, new Slot(amount, amount), null, null, null, null, null,
                null, null, null, null, null, false, false);
        }

        /** other에서 값이 있는 칸만 덮어쓴다. */
        public Slots overlay(Slots other) {
            return new Slots(
                pick(other.query, query), pick(other.region, region), pick(other.placeType, placeType),
                other.place != null ? other.place : place, pick(other.detailField, detailField),
                pick(other.amount, amount), pick(other.fromCurrency, fromCurrency), pick(other.toCurrency, toCurrency),
                pick(other.currency, currency), pick(other.coin, coin), pick(other.cryptoCurrency, cryptoCurrency),
                pick(other.text, text), pick(other.targetLanguage, targetLanguage), pick(other.screen, screen),
                other.radiusMeters != null ? other.radiusMeters : radiusMeters,
                other.walkingMinutes != null ? other.walkingMinutes : walkingMinutes,
                false, other.usePreviousAnswer || usePreviousAnswer);
        }

        /** 선택지로 고른 통화를 그 칸에 넣는다. */
        public Slots withCurrencySlot(String slotName, String code) {
            Slot chosen = new Slot(code, code);
            return switch (slotName) {
                case "fromCurrency" -> new Slots(query, region, placeType, place, detailField, amount, chosen, toCurrency,
                    currency, coin, cryptoCurrency, text, targetLanguage, screen, radiusMeters, walkingMinutes, false,
                    usePreviousAnswer);
                case "toCurrency" -> new Slots(query, region, placeType, place, detailField, amount, fromCurrency, chosen,
                    currency, coin, cryptoCurrency, text, targetLanguage, screen, radiusMeters, walkingMinutes, false,
                    usePreviousAnswer);
                case "currency" -> new Slots(query, region, placeType, place, detailField, amount, fromCurrency,
                    toCurrency, chosen, coin, cryptoCurrency, text, targetLanguage, screen, radiusMeters, walkingMinutes,
                    false, usePreviousAnswer);
                default -> this;
            };
        }

        public Slots withPlaceType(String newPlaceType) {
            return new Slots(query, region, newPlaceType, place, detailField, amount, fromCurrency, toCurrency,
                currency, coin, cryptoCurrency, text, targetLanguage, screen, radiusMeters, walkingMinutes, false,
                usePreviousAnswer);
        }

        public Slots withRegion(String newRegion) {
            return new Slots(query, newRegion, placeType, place, detailField, amount, fromCurrency, toCurrency, currency,
                coin, cryptoCurrency, text, targetLanguage, screen, radiusMeters, walkingMinutes, false,
                usePreviousAnswer);
        }

        private static <T> T pick(T preferred, T fallback) {
            if (preferred instanceof String string) {
                return string.isBlank() ? fallback : preferred;
            }
            if (preferred instanceof Slot slot) {
                return slot.isEmpty() ? fallback : preferred;
            }
            return preferred != null ? preferred : fallback;
        }
    }
}
