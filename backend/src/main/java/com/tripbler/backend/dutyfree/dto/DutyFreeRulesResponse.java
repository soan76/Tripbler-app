package com.tripbler.backend.dutyfree.dto;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * 입국 면세 규칙 응답(docs/duty-free-rules-api.md).
 *
 * <p>값은 {@code resources/duty-free/rules-*.json}에서 읽는다. 금액 한도는 미화(USD), 감면 상한은 원(KRW)이다.
 * 각 항목의 {@code sourceIds}는 {@link #sources()}의 {@code id}를 가리킨다. 환율은 넣지 않는다(환율 API 사용).
 *
 * <p>서비스가 모든 요청에 같은 객체를 돌려주므로 목록은 읽기 전용 복사본으로 둔다.
 * null 목록·null 원소는 여기서 막지 않고 {@code DutyFreeRulesValidator}가 위치와 함께 알린다.
 */
public record DutyFreeRulesResponse(
    String country,
    String countryName,
    String rulesVersion,
    LocalDate checkedDate,
    String currency,
    BasicAllowance basicAllowance,
    AgriculturalProducts agriculturalProducts,
    AgeRestriction ageRestriction,
    LiquorAllowance liquor,
    TobaccoAllowance tobacco,
    PerfumeAllowance perfume,
    SelfReportReduction selfReport,
    UndeclaredPenalty undeclaredPenalty,
    SimplifiedTaxRates simplifiedTaxRates,
    List<Source> sources,
    List<String> notes
) {

    public DutyFreeRulesResponse {
        sources = readOnly(sources);
        notes = readOnly(notes);
    }

    /** 읽기 전용 복사본. {@code List.copyOf}와 달리 null과 null 원소를 그대로 둬 검사기가 알리게 한다. */
    private static <T> List<T> readOnly(List<T> values) {
        return values == null ? null : Collections.unmodifiableList(new ArrayList<>(values));
    }

    /** 기본면세범위. 국내 면세점에서 산 물건의 구매가격도 이 한도에서 뺀다. */
    public record BasicAllowance(
        BigDecimal limitUsd,
        boolean includesDomesticDutyFreePurchases,
        List<String> sourceIds
    ) {
        public BasicAllowance {
            sourceIds = readOnly(sourceIds);
        }
    }

    /** 농림축수산물 면세 기준(기본면세범위 안에서 따로 적용). */
    public record AgriculturalProducts(
        BigDecimal maxKgPerItem,
        BigDecimal maxTotalKg,
        BigDecimal maxTotalPriceKrw,
        boolean countsTowardBasicAllowance,
        List<String> sourceIds
    ) {
        public AgriculturalProducts {
            sourceIds = readOnly(sourceIds);
        }
    }

    /**
     * 나이 제한. {@code ageBasis=BIRTH_YEAR}: 입국한 해 - 출생 연도가 {@code minimumAge} 미만이면
     * {@code appliesTo}의 별도면세범위를 받지 못한다(19세가 되는 해의 1월 1일을 맞이한 사람은 제외).
     */
    public record AgeRestriction(
        int minimumAge,
        String ageBasis,
        List<String> appliesTo,
        List<String> sourceIds
    ) {
        public AgeRestriction {
            appliesTo = readOnly(appliesTo);
            sourceIds = readOnly(sourceIds);
        }
    }

    /** 술 별도면세범위. 용량과 금액을 모두 지켜야 한다. {@code maxBottles}가 null이면 병 수 제한이 없다. */
    public record LiquorAllowance(
        BigDecimal maxTotalLiters,
        BigDecimal maxTotalUsd,
        Integer maxBottles,
        boolean includesDomesticDutyFreePurchases,
        boolean wholeItemTaxedWhenExceeded,
        List<String> sourceIds
    ) {
        public LiquorAllowance {
            sourceIds = readOnly(sourceIds);
        }
    }

    /** 담배 별도면세범위. {@code singleTypeOnly}면 두 종류 이상을 가져와도 한 종류만 면세된다. */
    public record TobaccoAllowance(
        boolean singleTypeOnly,
        boolean includesDomesticDutyFreePurchases,
        boolean wholeItemTaxedWhenExceeded,
        List<TobaccoLimit> types,
        List<String> sourceIds
    ) {
        public TobaccoAllowance {
            types = readOnly(types);
            sourceIds = readOnly(sourceIds);
        }
    }

    /** 담배 종류별 면세 수량. {@code unit}: STICK(개비), MILLILITER, GRAM. */
    public record TobaccoLimit(
        String type,
        BigDecimal quantity,
        String unit
    ) {
    }

    /** 향수 별도면세범위. */
    public record PerfumeAllowance(
        BigDecimal maxMilliliters,
        boolean includesDomesticDutyFreePurchases,
        boolean wholeItemTaxedWhenExceeded,
        List<String> sourceIds
    ) {
        public PerfumeAllowance {
            sourceIds = readOnly(sourceIds);
        }
    }

    /** 자진신고 감면: 관세의 {@code reductionRate}만큼, {@code maxReductionKrw}원까지. */
    public record SelfReportReduction(
        BigDecimal reductionRate,
        BigDecimal maxReductionKrw,
        List<String> sourceIds
    ) {
        public SelfReportReduction {
            sourceIds = readOnly(sourceIds);
        }
    }

    /** 미신고 적발 가산세(납부할 세액 대비). {@code repeatRate}는 2년 안에 2회 이상 적발된 경우다. */
    public record UndeclaredPenalty(
        BigDecimal rate,
        BigDecimal repeatRate,
        List<String> sourceIds
    ) {
        public UndeclaredPenalty {
            sourceIds = readOnly(sourceIds);
        }
    }

    /**
     * 여행자 휴대품 간이세율. {@code generalRate}는 별표 2 제4호(다른 호에 해당하지 않는 물품)이며
     * {@code generalRateExcludedCategories}에는 적용하지 않는다.
     */
    public record SimplifiedTaxRates(
        BigDecimal generalRate,
        List<String> generalRateExcludedCategories,
        List<CategoryRate> categoryRates,
        List<String> sourceIds
    ) {
        public SimplifiedTaxRates {
            generalRateExcludedCategories = readOnly(generalRateExcludedCategories);
            categoryRates = readOnly(categoryRates);
            sourceIds = readOnly(sourceIds);
        }
    }

    /**
     * 품목별 간이세율. {@code baseAmountKrw}와 {@code thresholdKrw}가 있으면
     * 과세가격이 thresholdKrw를 넘을 때 세액 = baseAmountKrw + (과세가격 - thresholdKrw) × rate 이다.
     * thresholdKrw 이하에 대한 규칙은 별표에 따로 없다(문서 4절 참고).
     */
    public record CategoryRate(
        String category,
        BigDecimal rate,
        BigDecimal baseAmountKrw,
        BigDecimal thresholdKrw
    ) {
    }

    /** 값의 출처. {@code version}은 확인한 법령의 시행일·공포 번호다. */
    public record Source(
        String id,
        String title,
        String url,
        String version,
        LocalDate checkedDate
    ) {
    }
}
