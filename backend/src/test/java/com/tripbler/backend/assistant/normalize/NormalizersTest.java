package com.tripbler.backend.assistant.normalize;

import static org.assertj.core.api.Assertions.assertThat;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import com.tripbler.backend.assistant.interpret.Interpretation.Slot;
import com.tripbler.backend.crypto.domain.CryptoCoin;

import tools.jackson.databind.json.JsonMapper;

// 정규화 규칙은 LLM 없이 확인한다(설계 3-3 "NLU 완료 조건").
class NormalizersTest {

    @ParameterizedTest
    @CsvSource(delimiter = '|', value = {
        "3만 5천 엔| 35000",
        "3만5천엔| 35000",
        "35,000엔| 35000",
        "1.5k| 1500",
        "$20| 20",
        "2억| 200000000",
        "100달러| 100",
        "1.5만 엔| 15000",
        "3천5백 원| 3500",
        "3십만 원| 300000"
    })
    void 금액_원문을_숫자로_바꾼다(String text, String expected) {
        assertThat(AmountNormalizer.resolve(new Slot(text, null)))
            .hasValueSatisfying(amount -> assertThat(amount).isEqualByComparingTo(expected));
    }

    // 작은 단위(십·백·천)와 큰 단위(만·억)를 곱해 읽는다. 예전에는 "3백만"을 300으로 읽었다.
    @ParameterizedTest
    @CsvSource(delimiter = '|', value = {
        "3백만 원| 3000000",
        "5천만 원| 50000000",
        "3억 5천만 원| 350000000",
        "3억5천만| 350000000",
        "1억 2천3백만 원| 123000000",
        "5천 만 원| 50000000",
        "1조| 1000000000000",
        "5 million yen| 5000000",
        "2.5 Million| 2500000",
        "3 billion won| 3000000000",
        "5 thousand yen| 5000",
        "1 million 500 thousand| 1500000"
    })
    void 복합_단위_금액을_곱해서_읽는다(String text, String expected) {
        assertThat(AmountNormalizer.resolve(new Slot(text, null)))
            .hasValueSatisfying(amount -> assertThat(amount).isEqualByComparingTo(expected));
    }

    // 영어 단위 뒤에 라틴 문자가 이어지면 단위가 아니다. 예전에는 "100 KRW"의 K를 천으로 읽어 100,000이 됐다.
    @ParameterizedTest
    @CsvSource(delimiter = '|', value = {
        "100 KRW| 100",
        "100 krw| 100",
        "100 kip| 100",
        "50 Kč| 50",
        "20 Kwacha| 20",
        "2 thousands| 2000",
        "3 millions| 3000000",
        "5k원| 5000",
        "5k 엔| 5000",
        "1.5K| 1500",
        "2 million원| 2000000"
    })
    void 통화_이름의_K는_단위로_읽지_않는다(String text, String expected) {
        assertThat(AmountNormalizer.resolve(new Slot(text, null)))
            .hasValueSatisfying(amount -> assertThat(amount).isEqualByComparingTo(expected));
    }

    @Test
    void 앞_숫자가_없는_단위는_원문으로_읽지_않고_LLM_값을_쓴다() {
        assertThat(AmountNormalizer.resolve(new Slot("만 엔", "10000")))
            .hasValueSatisfying(amount -> assertThat(amount).isEqualByComparingTo("10000"));
        assertThat(AmountNormalizer.resolve(new Slot("만 엔", null))).isEmpty();
    }

    // 끝의 0을 지운 값이 3E+4 같은 지수 표기로 응답 JSON에 나가지 않게 한다.
    @Test
    void 금액은_지수_표기_없이_돌려준다() throws Exception {
        BigDecimal fromText = AmountNormalizer.resolve(new Slot("3만 엔", null)).orElseThrow();
        BigDecimal fromValue = AmountNormalizer.resolve(new Slot("삼만 엔", "30000.00")).orElseThrow();
        BigDecimal decimal = AmountNormalizer.resolve(new Slot("1.50달러", null)).orElseThrow();

        assertThat(fromText.toString()).isEqualTo("30000");
        assertThat(fromValue.toString()).isEqualTo("30000");
        assertThat(decimal.toString()).isEqualTo("1.5");
        String json = JsonMapper.builder().build()
            .writeValueAsString(Map.of("amount", fromText));
        assertThat(json).isEqualTo("{\"amount\":30000}");
    }

    @Test
    void 금액이_0_이하이거나_1조를_넘으면_받지_않는다() {
        assertThat(AmountNormalizer.resolve(new Slot("0엔", null))).isEmpty();
        // 부호를 버리고 5로 읽지 않는다. LLM 값으로 대신하지도 않는다.
        assertThat(AmountNormalizer.resolve(new Slot("-5엔", "5"))).isEmpty();
        assertThat(AmountNormalizer.resolve(new Slot("마이너스 3만 원", "30000"))).isEmpty();
        assertThat(AmountNormalizer.resolve(new Slot("2000000000000", null))).isEmpty();
        assertThat(AmountNormalizer.resolve(new Slot("1000000000000", null)))
            .hasValueSatisfying(amount -> assertThat(amount).isEqualByComparingTo("1000000000000"));
    }

    @Test
    void 원문을_읽지_못하면_순수한_숫자_값만_쓴다() {
        assertThat(AmountNormalizer.resolve(new Slot("삼만 엔", "30000"))).contains(new BigDecimal("30000"));
        assertThat(AmountNormalizer.resolve(new Slot("삼만 엔", "삼만"))).isEmpty();
        assertThat(AmountNormalizer.resolve(new Slot(null, "-5"))).isEmpty();
    }

    @Test
    void 통화_이름과_기호를_코드로_바꾼다() {
        assertThat(CurrencyNormalizer.resolve(new Slot("엔", null), List.of()))
            .isEqualTo(new CurrencyNormalizer.Resolved("JPY"));
        assertThat(CurrencyNormalizer.resolve(new Slot("3만 엔", null), List.of()))
            .isEqualTo(new CurrencyNormalizer.Resolved("JPY"));
        assertThat(CurrencyNormalizer.resolve(new Slot("유로", null), List.of()))
            .isEqualTo(new CurrencyNormalizer.Resolved("EUR"));
        assertThat(CurrencyNormalizer.resolve(new Slot("usd", null), List.of()))
            .isEqualTo(new CurrencyNormalizer.Resolved("USD"));
    }

    @Test
    void 겹치는_통화는_여행_나라로_정하고_정하지_못하면_후보를_돌려준다() {
        assertThat(CurrencyNormalizer.resolve(new Slot("달러", null), List.of("AU")))
            .isEqualTo(new CurrencyNormalizer.Resolved("AUD"));
        assertThat(CurrencyNormalizer.resolve(new Slot("¥", null), List.of("CN")))
            .isEqualTo(new CurrencyNormalizer.Resolved("CNY"));
        assertThat(CurrencyNormalizer.resolve(new Slot("달러", null), List.of()))
            .isInstanceOf(CurrencyNormalizer.Ambiguous.class);
        // 여행 나라가 여럿이고 후보가 둘 이상 남으면 고르지 않는다.
        assertThat(CurrencyNormalizer.resolve(new Slot("달러", null), List.of("US", "CA")))
            .isInstanceOf(CurrencyNormalizer.Ambiguous.class);
    }

    @Test
    void 지원하지_않는_통화와_LLM이_만든_코드는_받지_않는다() {
        assertThat(CurrencyNormalizer.resolve(new Slot("도지코인", "XYZ"), List.of()))
            .isInstanceOf(CurrencyNormalizer.Unknown.class);
        // 원문을 모를 때만 LLM 값을 지원 목록으로 확인해 쓴다.
        assertThat(CurrencyNormalizer.resolve(new Slot(null, "eur"), List.of()))
            .isEqualTo(new CurrencyNormalizer.Resolved("EUR"));
    }

    @Test
    void 언어_이름을_코드로_바꾸고_모르는_언어는_빈_값이다() {
        assertThat(LanguageNormalizer.resolve(new Slot("일본어로", null))).contains("ja");
        assertThat(LanguageNormalizer.resolve(new Slot("in English", "en"))).contains("en");
        assertThat(LanguageNormalizer.resolve(new Slot("클링온어", "tlh"))).isEmpty();
    }

    @Test
    void 코인_이름과_약어를_서버_코인으로_바꾼다() {
        assertThat(CoinNormalizer.resolve(new Slot("비트코인", null))).contains(CryptoCoin.BTC);
        assertThat(CoinNormalizer.resolve(new Slot("eth", null))).contains(CryptoCoin.ETH);
        assertThat(CoinNormalizer.resolve(new Slot("시바이누", "SHIB"))).isEqualTo(Optional.empty());
    }

    @Test
    void 화면_이름은_허용_목록만_받는다() {
        assertThat(ScreenNormalizer.resolve("compass"))
            .contains(new ScreenNormalizer.Target("tab.open", "map"));
        assertThat(ScreenNormalizer.resolve("photo_translation"))
            .contains(new ScreenNormalizer.Target("screen.open", "photo_translation"));
        assertThat(ScreenNormalizer.resolve("settings")).isEmpty();
        assertThat(ScreenNormalizer.resolve("../admin")).isEmpty();
    }

    @Test
    void 도보_시간은_분당_80m로_바꾸고_범위_밖은_검증_실패다() {
        assertThat(RadiusNormalizer.resolve(null, 10))
            .isEqualTo(new RadiusNormalizer.Valid(new RadiusNormalizer.Radius(800, 10)));
        assertThat(RadiusNormalizer.resolve(500, null))
            .isEqualTo(new RadiusNormalizer.Valid(new RadiusNormalizer.Radius(500, null)));
        assertThat(RadiusNormalizer.resolve(null, null)).isInstanceOf(RadiusNormalizer.None.class);
        assertThat(RadiusNormalizer.resolve(0, null)).isInstanceOf(RadiusNormalizer.Invalid.class);
        assertThat(RadiusNormalizer.resolve(60_000, null)).isInstanceOf(RadiusNormalizer.Invalid.class);
        assertThat(RadiusNormalizer.resolve(null, 500)).isInstanceOf(RadiusNormalizer.Invalid.class);
    }

    @Test
    void 직선거리로_반경_안인지_판단하고_좌표가_없으면_뺀다() {
        // 위도 0.001도 ≈ 111m
        assertThat(RadiusNormalizer.within(34.701, 135.5, 34.7, 135.5, 150)).isTrue();
        assertThat(RadiusNormalizer.within(34.71, 135.5, 34.7, 135.5, 150)).isFalse();
        assertThat(RadiusNormalizer.within(null, null, 34.7, 135.5, 150)).isFalse();
    }
}
