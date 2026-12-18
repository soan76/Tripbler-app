package com.tripbler.backend.assistant.normalize;

import java.math.BigDecimal;
import java.util.Locale;
import java.util.Optional;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import com.tripbler.backend.assistant.interpret.Interpretation.Slot;

/**
 * 금액 원문을 숫자로 바꾼다. 한글 단위(조·억·만과 천·백·십), 영어 단위(thousand·million·billion·trillion, k),
 * 쉼표·소수점 표기를 읽는다. 0 이하이거나 1조를 넘으면 받지 않는다.
 *
 * <p>원문을 읽지 못하면 LLM이 낸 값이 순수한 숫자일 때만 쓴다. 결과는 지수 표기 없이(소수 자릿수 0 이상) 돌려준다.
 */
public final class AmountNormalizer {

    public static final BigDecimal MAX_AMOUNT = new BigDecimal("1000000000000");

    // "-5엔", "마이너스 5"처럼 음수 표시가 있으면 숫자만 떼어 읽지 않는다(부호를 버리면 5로 바뀐다).
    private static final Pattern NEGATIVE = Pattern.compile("(?:[-−]\\s*[0-9]|마이너스)");

    // 영어 단위는 뒤에 라틴 문자가 이어지면 단위가 아니다("100 KRW", "100 kip", "50 Kč"의 K). "5k원"은 단위다.
    private static final String NOT_LATIN = "(?!\\p{IsLatin})";

    // 숫자 + 작은 단위(십·백·천·k·thousand) + 큰 단위(만·억·조·million·billion·trillion) 묶음.
    // "3만 5천", "3백만", "5천만", "3억 5천만", "1.5k", "35,000", "5 million".
    private static final Pattern PART = Pattern.compile(
        "([0-9][0-9,]*(?:\\.[0-9]+)?)\\s*(십|백|천|(?:k|thousands?)" + NOT_LATIN + ")?\\s*(만|억|조|(?:millions?|billions?|trillions?)" + NOT_LATIN + ")?",
        Pattern.CASE_INSENSITIVE);

    private AmountNormalizer() {
    }

    public static Optional<BigDecimal> resolve(Slot slot) {
        if (slot == null) {
            return Optional.empty();
        }
        Optional<BigDecimal> fromText = parse(slot.text());
        if (fromText.isPresent()) {
            return fromText.filter(AmountNormalizer::inRange);
        }
        return plainNumber(slot.value()).filter(AmountNormalizer::inRange);
    }

    /**
     * 큰 단위(만·억 등)가 나오면 그 앞까지 모은 값(section)에 곱해 합계에 더한다.
     * "3억 5천만" = 3×1억 + (5×천)×만, "3만 5천" = 3×만 + 5×천.
     */
    static Optional<BigDecimal> parse(String text) {
        if (text == null || text.isBlank()) {
            return Optional.empty();
        }
        if (NEGATIVE.matcher(text).find()) {
            return Optional.of(BigDecimal.ZERO);
        }
        Matcher matcher = PART.matcher(text);
        BigDecimal total = BigDecimal.ZERO;
        BigDecimal section = BigDecimal.ZERO;
        boolean found = false;
        while (matcher.find()) {
            String digits = matcher.group(1).replace(",", "");
            BigDecimal number;
            try {
                number = new BigDecimal(digits);
            } catch (NumberFormatException exception) {
                return Optional.empty();
            }
            section = section.add(number.multiply(smallUnit(matcher.group(2))));
            if (matcher.group(3) != null) {
                total = total.add(section.multiply(bigUnit(matcher.group(3))));
                section = BigDecimal.ZERO;
            }
            found = true;
        }
        return found ? Optional.of(plain(total.add(section))) : Optional.empty();
    }

    private static BigDecimal smallUnit(String unit) {
        if (unit == null) {
            return BigDecimal.ONE;
        }
        return switch (unit.toLowerCase(Locale.ROOT)) {
            case "십" -> BigDecimal.TEN;
            case "백" -> new BigDecimal("100");
            case "천", "k", "thousand", "thousands" -> new BigDecimal("1000");
            default -> BigDecimal.ONE;
        };
    }

    private static BigDecimal bigUnit(String unit) {
        return switch (unit.toLowerCase(Locale.ROOT)) {
            case "만" -> new BigDecimal("10000");
            case "million", "millions" -> new BigDecimal("1000000");
            case "억" -> new BigDecimal("100000000");
            case "billion", "billions" -> new BigDecimal("1000000000");
            case "조", "trillion", "trillions" -> new BigDecimal("1000000000000");
            default -> BigDecimal.ONE;
        };
    }

    private static Optional<BigDecimal> plainNumber(String value) {
        if (value == null || !value.strip().matches("[0-9]+(\\.[0-9]+)?")) {
            return Optional.empty();
        }
        return Optional.of(plain(new BigDecimal(value.strip())));
    }

    /** 끝의 0을 지우되 소수 자릿수를 0 밑으로 내리지 않는다(30000이 3E+4로 직렬화되지 않게). */
    static BigDecimal plain(BigDecimal amount) {
        BigDecimal stripped = amount.stripTrailingZeros();
        return stripped.scale() < 0 ? stripped.setScale(0) : stripped;
    }

    private static boolean inRange(BigDecimal amount) {
        return amount.signum() > 0 && amount.compareTo(MAX_AMOUNT) <= 0;
    }
}
