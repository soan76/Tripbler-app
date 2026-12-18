package com.tripbler.backend.assistant.normalize;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

import com.tripbler.backend.assistant.interpret.Interpretation.Slot;

/**
 * 통화 이름·기호·코드를 ISO 4217 코드로 바꾼다. 지원 목록 밖이면 모름이다.
 *
 * <p>`달러`, `¥`처럼 여러 통화가 겹치면 여행 나라의 통화로 하나를 정하고, 정하지 못하면 후보를 돌려준다(되묻기).
 * 여행 나라가 여럿이고 후보가 둘 이상 남으면 여행 정보만으로 정하지 않는다.
 */
public final class CurrencyNormalizer {

    /** 환율 서비스(Frankfurter와 대체 출처)가 다루는 통화. */
    public static final Set<String> SUPPORTED = Set.of(
        "AUD", "BRL", "CAD", "CHF", "CNY", "CZK", "DKK", "EUR", "GBP", "HKD", "HUF", "IDR", "ILS", "INR",
        "ISK", "JPY", "KRW", "MXN", "MYR", "NOK", "NZD", "PHP", "PLN", "RON", "SEK", "SGD", "THB", "TRY",
        "USD", "ZAR", "VND", "TWD");

    private static final List<String> DOLLARS = List.of("USD", "AUD", "CAD", "HKD", "SGD", "NZD", "TWD");

    // 원문 → 후보. 앞뒤 공백과 대소문자는 무시한다. 기호와 한국어 이름 위주이며, 코드는 SUPPORTED로 따로 본다.
    private static final Map<String, List<String>> ALIASES = buildAliases();

    private static final Map<String, String> COUNTRY_CURRENCY = buildCountryCurrencies();

    public sealed interface Result permits Resolved, Ambiguous, Unknown {
    }

    public record Resolved(String code) implements Result {
    }

    public record Ambiguous(List<String> candidates) implements Result {
    }

    public record Unknown() implements Result {
    }

    private CurrencyNormalizer() {
    }

    public static Result resolve(Slot slot, List<String> travelCountries) {
        if (slot == null || slot.isEmpty()) {
            return new Unknown();
        }

        List<String> candidates = candidates(slot.text());
        if (candidates.isEmpty()) {
            // 원문을 모르면 LLM 값이 지원 코드일 때만 쓴다.
            String value = code(slot.value());
            return value != null ? new Resolved(value) : new Unknown();
        }
        if (candidates.size() == 1) {
            return new Resolved(candidates.get(0));
        }

        Set<String> travelCurrencies = travelCurrencies(travelCountries);
        List<String> matching = candidates.stream().filter(travelCurrencies::contains).toList();
        if (matching.size() == 1) {
            return new Resolved(matching.get(0));
        }
        return new Ambiguous(candidates);
    }

    /** 여행 나라가 모두 같은 통화를 쓰면 그 통화, 아니면 null. */
    public static String singleTravelCurrency(List<String> travelCountries) {
        Set<String> currencies = travelCurrencies(travelCountries);
        return currencies.size() == 1 ? currencies.iterator().next() : null;
    }

    /** 지원 통화 코드면 대문자 코드, 아니면 null. */
    public static String code(String value) {
        if (value == null) {
            return null;
        }
        String upper = value.strip().toUpperCase(Locale.ROOT);
        return SUPPORTED.contains(upper) ? upper : null;
    }

    private static List<String> candidates(String text) {
        if (text == null || text.isBlank()) {
            return List.of();
        }
        String key = stripAmount(text.strip().toLowerCase(Locale.ROOT));
        List<String> aliases = ALIASES.get(key);
        if (aliases != null) {
            return aliases;
        }
        String asCode = code(key);
        return asCode != null ? List.of(asCode) : List.of();
    }

    // "3만 엔", "$20"처럼 금액이 함께 온 원문에서 통화 부분만 남긴다.
    private static String stripAmount(String text) {
        String withoutNumbers = text.replaceAll("([0-9][0-9.,]*\\s*(억|만|천|백|k)?\\s*)+", " ")
            .replaceAll("\\s+", " ")
            .strip();
        if (withoutNumbers.endsWith("화") && ALIASES.containsKey(withoutNumbers.substring(0, withoutNumbers.length() - 1))) {
            return withoutNumbers.substring(0, withoutNumbers.length() - 1);
        }
        return withoutNumbers;
    }

    private static Set<String> travelCurrencies(List<String> travelCountries) {
        Set<String> currencies = new LinkedHashSet<>();
        if (travelCountries == null) {
            return currencies;
        }
        for (String country : travelCountries) {
            String currency = COUNTRY_CURRENCY.get(country.toUpperCase(Locale.ROOT));
            if (currency != null) {
                currencies.add(currency);
            }
        }
        return currencies;
    }

    private static Map<String, List<String>> buildAliases() {
        Map<String, List<String>> aliases = new LinkedHashMap<>();
        aliases.put("달러", DOLLARS);
        aliases.put("불", DOLLARS);
        aliases.put("$", DOLLARS);
        aliases.put("dollar", DOLLARS);
        aliases.put("dollars", DOLLARS);
        aliases.put("미국 달러", List.of("USD"));
        aliases.put("미국달러", List.of("USD"));
        aliases.put("us$", List.of("USD"));
        aliases.put("호주 달러", List.of("AUD"));
        aliases.put("호주달러", List.of("AUD"));
        aliases.put("캐나다 달러", List.of("CAD"));
        aliases.put("캐나다달러", List.of("CAD"));
        aliases.put("홍콩 달러", List.of("HKD"));
        aliases.put("홍콩달러", List.of("HKD"));
        aliases.put("싱가포르 달러", List.of("SGD"));
        aliases.put("싱가포르달러", List.of("SGD"));
        aliases.put("뉴질랜드 달러", List.of("NZD"));
        aliases.put("대만 달러", List.of("TWD"));
        aliases.put("¥", List.of("JPY", "CNY"));
        aliases.put("￥", List.of("JPY", "CNY"));
        aliases.put("엔", List.of("JPY"));
        aliases.put("円", List.of("JPY"));
        aliases.put("일본 엔", List.of("JPY"));
        aliases.put("위안", List.of("CNY"));
        aliases.put("元", List.of("CNY"));
        aliases.put("인민폐", List.of("CNY"));
        aliases.put("원", List.of("KRW"));
        aliases.put("₩", List.of("KRW"));
        aliases.put("유로", List.of("EUR"));
        aliases.put("€", List.of("EUR"));
        aliases.put("파운드", List.of("GBP"));
        aliases.put("£", List.of("GBP"));
        aliases.put("바트", List.of("THB"));
        aliases.put("동", List.of("VND"));
        aliases.put("베트남 동", List.of("VND"));
        aliases.put("프랑", List.of("CHF"));
        aliases.put("스위스 프랑", List.of("CHF"));
        aliases.put("페소", List.of("MXN", "PHP"));
        aliases.put("링깃", List.of("MYR"));
        aliases.put("루피아", List.of("IDR"));
        aliases.put("루피", List.of("INR"));
        aliases.put("리라", List.of("TRY"));
        aliases.put("크로나", List.of("SEK", "ISK"));
        aliases.put("크로네", List.of("NOK", "DKK"));
        return Map.copyOf(aliases);
    }

    private static Map<String, String> buildCountryCurrencies() {
        Map<String, String> map = new LinkedHashMap<>();
        map.put("KR", "KRW");
        map.put("JP", "JPY");
        map.put("CN", "CNY");
        map.put("US", "USD");
        map.put("AU", "AUD");
        map.put("CA", "CAD");
        map.put("HK", "HKD");
        map.put("SG", "SGD");
        map.put("NZ", "NZD");
        map.put("TW", "TWD");
        map.put("TH", "THB");
        map.put("VN", "VND");
        map.put("GB", "GBP");
        map.put("CH", "CHF");
        map.put("MX", "MXN");
        map.put("PH", "PHP");
        map.put("MY", "MYR");
        map.put("ID", "IDR");
        map.put("IN", "INR");
        map.put("TR", "TRY");
        map.put("SE", "SEK");
        map.put("NO", "NOK");
        map.put("DK", "DKK");
        map.put("IS", "ISK");
        map.put("CZ", "CZK");
        map.put("HU", "HUF");
        map.put("PL", "PLN");
        map.put("RO", "RON");
        map.put("IL", "ILS");
        map.put("BR", "BRL");
        map.put("ZA", "ZAR");
        for (String euro : new ArrayList<>(List.of("AT", "BE", "HR", "CY", "EE", "FI", "FR", "DE", "GR", "IE", "IT",
            "LV", "LT", "LU", "MT", "NL", "PT", "SK", "SI", "ES"))) {
            map.put(euro, "EUR");
        }
        return Map.copyOf(map);
    }
}
