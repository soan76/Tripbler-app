package com.tripbler.backend.dutyfree.service;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.Comparator;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

import com.tripbler.backend.dutyfree.dto.DutyFreeRulesResponse;
import com.tripbler.backend.dutyfree.dto.DutyFreeRulesResponse.CategoryRate;
import com.tripbler.backend.dutyfree.dto.DutyFreeRulesResponse.Source;
import com.tripbler.backend.dutyfree.dto.DutyFreeRulesResponse.TobaccoLimit;

/**
 * 면세 규칙 파일 검사. 빠진 값, 범위를 벗어난 값, 알 수 없는 코드 값, 없는 출처를 가리키는 항목,
 * 출처 확인일과 맞지 않는 판 정보가 있으면 {@link IllegalStateException}으로 서버 시작을 멈춘다.
 *
 * <p>코드 값 목록은 앱이 알아보는 값이다(docs/duty-free-rules-api.md 2절). 새 값을 쓰려면 앱과 함께 이 목록을 늘린다.
 */
final class DutyFreeRulesValidator {

    private static final Set<String> TOBACCO_UNITS = Set.of("STICK", "MILLILITER", "GRAM");
    private static final Set<String> TOBACCO_TYPES = Set.of(
        "CIGARETTE", "CIGAR", "HEATED_TOBACCO", "NICOTINE_LIQUID", "E_CIGARETTE_OTHER", "OTHER_TOBACCO"
    );
    private static final Set<String> AGE_BASES = Set.of("BIRTH_YEAR");
    // 향수는 나이 제한 대상이 아니다(관세법 시행규칙 제48조 제3항).
    private static final Set<String> AGE_RESTRICTED_ITEMS = Set.of("LIQUOR", "TOBACCO");
    private static final Set<String> TAX_RATE_CATEGORIES = Set.of(
        "GAMING_MACHINE", "JEWELRY_PRECIOUS_METAL", "LUXURY_WATCH_BAG",
        "FUR_PRODUCT", "LEATHER_TEXTILE_FOOTWEAR", "DEER_ANTLER"
    );
    private static final Set<String> GENERAL_RATE_EXCLUDED_CATEGORIES = Set.of(
        "LIQUOR", "TOBACCO", "HIGH_END_FUR", "HIGH_END_CARPET", "HIGH_END_FURNITURE",
        "PASSENGER_CAR", "HUNTING_GUN"
    );

    private DutyFreeRulesValidator() {
    }

    static void validate(DutyFreeRulesResponse rules, String location) {
        new Check(location).run(rules);
    }

    private record Check(String location) {

        void run(DutyFreeRulesResponse rules) {
            require(rules != null, "내용이 비어 있습니다");
            require(rules.country() != null && rules.country().matches("^[A-Z]{2}$"),
                "country는 영문 대문자 2자리여야 합니다");
            require(notBlank(rules.countryName()), "countryName이 없습니다");
            require(notBlank(rules.rulesVersion()), "rulesVersion이 없습니다");
            require(rules.checkedDate() != null, "checkedDate가 없습니다");
            require("USD".equals(rules.currency()), "currency는 USD여야 합니다");

            Set<String> sourceIds = sourceIds(rules.sources());
            version(rules);

            var basic = rules.basicAllowance();
            require(basic != null, "basicAllowance가 없습니다");
            positive(basic.limitUsd(), "basicAllowance.limitUsd");
            sources(basic.sourceIds(), sourceIds, "basicAllowance");

            var agriculture = rules.agriculturalProducts();
            require(agriculture != null, "agriculturalProducts가 없습니다");
            positive(agriculture.maxKgPerItem(), "agriculturalProducts.maxKgPerItem");
            positive(agriculture.maxTotalKg(), "agriculturalProducts.maxTotalKg");
            positive(agriculture.maxTotalPriceKrw(), "agriculturalProducts.maxTotalPriceKrw");
            sources(agriculture.sourceIds(), sourceIds, "agriculturalProducts");

            var age = rules.ageRestriction();
            require(age != null, "ageRestriction이 없습니다");
            require(age.minimumAge() > 0, "ageRestriction.minimumAge는 0보다 커야 합니다");
            require(known(AGE_BASES, age.ageBasis()), "ageRestriction.ageBasis를 알 수 없습니다");
            knownValues(age.appliesTo(), AGE_RESTRICTED_ITEMS, "ageRestriction.appliesTo");
            require(!age.appliesTo().isEmpty(), "ageRestriction.appliesTo가 비어 있습니다");
            sources(age.sourceIds(), sourceIds, "ageRestriction");

            var liquor = rules.liquor();
            require(liquor != null, "liquor가 없습니다");
            positive(liquor.maxTotalLiters(), "liquor.maxTotalLiters");
            positive(liquor.maxTotalUsd(), "liquor.maxTotalUsd");
            require(liquor.maxBottles() == null || liquor.maxBottles() > 0,
                "liquor.maxBottles는 없거나 0보다 커야 합니다");
            sources(liquor.sourceIds(), sourceIds, "liquor");

            var tobacco = rules.tobacco();
            require(tobacco != null, "tobacco가 없습니다");
            require(tobacco.types() != null && !tobacco.types().isEmpty(), "tobacco.types가 없습니다");
            Set<String> tobaccoTypes = new HashSet<>();
            for (TobaccoLimit limit : tobacco.types()) {
                require(limit != null && notBlank(limit.type()), "tobacco.types의 type이 없습니다");
                require(TOBACCO_TYPES.contains(limit.type()), "tobacco.types의 type을 알 수 없습니다: " + limit.type());
                require(tobaccoTypes.add(limit.type()), "tobacco.types가 중복되었습니다: " + limit.type());
                positive(limit.quantity(), "tobacco." + limit.type() + ".quantity");
                require(known(TOBACCO_UNITS, limit.unit()), "tobacco." + limit.type() + ".unit을 알 수 없습니다");
            }
            sources(tobacco.sourceIds(), sourceIds, "tobacco");

            var perfume = rules.perfume();
            require(perfume != null, "perfume이 없습니다");
            positive(perfume.maxMilliliters(), "perfume.maxMilliliters");
            sources(perfume.sourceIds(), sourceIds, "perfume");

            var selfReport = rules.selfReport();
            require(selfReport != null, "selfReport가 없습니다");
            rate(selfReport.reductionRate(), "selfReport.reductionRate");
            positive(selfReport.maxReductionKrw(), "selfReport.maxReductionKrw");
            sources(selfReport.sourceIds(), sourceIds, "selfReport");

            var penalty = rules.undeclaredPenalty();
            require(penalty != null, "undeclaredPenalty가 없습니다");
            rate(penalty.rate(), "undeclaredPenalty.rate");
            rate(penalty.repeatRate(), "undeclaredPenalty.repeatRate");
            sources(penalty.sourceIds(), sourceIds, "undeclaredPenalty");

            var taxRates = rules.simplifiedTaxRates();
            require(taxRates != null, "simplifiedTaxRates가 없습니다");
            rate(taxRates.generalRate(), "simplifiedTaxRates.generalRate");
            knownValues(taxRates.generalRateExcludedCategories(), GENERAL_RATE_EXCLUDED_CATEGORIES,
                "simplifiedTaxRates.generalRateExcludedCategories");
            require(taxRates.categoryRates() != null && !taxRates.categoryRates().isEmpty(),
                "simplifiedTaxRates.categoryRates가 없습니다");
            Set<String> categories = new HashSet<>();
            for (CategoryRate category : taxRates.categoryRates()) {
                require(category != null && notBlank(category.category()),
                    "simplifiedTaxRates.categoryRates의 category가 없습니다");
                require(TAX_RATE_CATEGORIES.contains(category.category()),
                    "simplifiedTaxRates.categoryRates의 category를 알 수 없습니다: " + category.category());
                require(categories.add(category.category()),
                    "simplifiedTaxRates.categoryRates가 중복되었습니다: " + category.category());
                rate(category.rate(), "simplifiedTaxRates." + category.category() + ".rate");
                require((category.baseAmountKrw() == null) == (category.thresholdKrw() == null),
                    "simplifiedTaxRates." + category.category() + "의 baseAmountKrw와 thresholdKrw는 함께 있어야 합니다");
            }
            sources(taxRates.sourceIds(), sourceIds, "simplifiedTaxRates");

            require(rules.notes() != null, "notes가 없습니다");
            for (String note : rules.notes()) {
                require(notBlank(note), "notes에 빈 값이 있습니다");
            }
        }

        /**
         * 최상위 {@code checkedDate}는 출처 확인일 중 가장 늦은 날이고, {@code rulesVersion}은 {@code <country>-<checkedDate>}다.
         * 앱은 rulesVersion으로 규칙이 바뀌었는지 알아보므로 값을 고치고 판을 안 올리는 실수를 막는다.
         */
        private void version(DutyFreeRulesResponse rules) {
            LocalDate latest = rules.sources().stream()
                .map(Source::checkedDate)
                .max(Comparator.naturalOrder())
                .orElseThrow();
            require(rules.checkedDate().equals(latest),
                "checkedDate는 sources[].checkedDate 중 가장 늦은 날(" + latest + ")과 같아야 합니다");
            String expected = rules.country() + "-" + rules.checkedDate();
            require(expected.equals(rules.rulesVersion()), "rulesVersion은 " + expected + "여야 합니다");
        }

        /** 목록이 있고 원소가 모두 {@code allowed}에 있어야 한다(null 원소 포함 검사). */
        private void knownValues(List<String> values, Set<String> allowed, String field) {
            require(values != null, field + "가 없습니다");
            for (String value : values) {
                require(known(allowed, value), field + "에 알 수 없는 값이 있습니다: " + value);
            }
        }

        private Set<String> sourceIds(List<Source> sources) {
            require(sources != null && !sources.isEmpty(), "sources가 없습니다");
            Set<String> ids = new HashSet<>();
            for (Source source : sources) {
                require(source != null && notBlank(source.id()), "sources의 id가 없습니다");
                require(ids.add(source.id()), "sources의 id가 중복되었습니다: " + source.id());
                require(notBlank(source.title()), "sources." + source.id() + ".title이 없습니다");
                require(source.url() != null && source.url().startsWith("https://"),
                    "sources." + source.id() + ".url은 https 주소여야 합니다");
                require(notBlank(source.version()), "sources." + source.id() + ".version이 없습니다");
                require(source.checkedDate() != null, "sources." + source.id() + ".checkedDate가 없습니다");
            }
            return ids;
        }

        private void sources(List<String> ids, Set<String> known, String field) {
            require(ids != null && !ids.isEmpty(), field + ".sourceIds가 없습니다");
            for (String id : ids) {
                require(known.contains(id), field + ".sourceIds가 없는 출처를 가리킵니다: " + id);
            }
        }

        private void positive(BigDecimal value, String field) {
            require(value != null && value.signum() > 0, field + "는 0보다 커야 합니다");
        }

        private void rate(BigDecimal value, String field) {
            require(value != null && value.signum() > 0 && value.compareTo(BigDecimal.ONE) <= 0,
                field + "는 0보다 크고 1 이하여야 합니다");
        }

        private void require(boolean condition, String message) {
            if (!condition) {
                throw new IllegalStateException("면세 규칙 파일이 잘못되었습니다(" + location + "): " + message);
            }
        }

        /** {@code Set.of}의 contains(null)은 NPE를 던지므로 null을 먼저 거른다. */
        private static boolean known(Set<String> allowed, String value) {
            return value != null && allowed.contains(value);
        }

        private static boolean notBlank(String value) {
            return value != null && !value.isBlank();
        }
    }
}
