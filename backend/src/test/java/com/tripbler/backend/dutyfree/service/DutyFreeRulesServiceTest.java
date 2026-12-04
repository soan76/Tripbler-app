package com.tripbler.backend.dutyfree.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.assertj.core.api.Assertions.tuple;

import java.io.IOException;
import java.math.BigDecimal;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.LocalDate;
import java.util.Set;
import java.util.function.Consumer;
import java.util.stream.Collectors;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.core.io.ClassPathResource;
import org.springframework.core.io.FileSystemResource;
import org.springframework.core.io.Resource;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.dutyfree.dto.DutyFreeRulesResponse;
import com.tripbler.backend.dutyfree.dto.DutyFreeRulesResponse.CategoryRate;
import com.tripbler.backend.dutyfree.dto.DutyFreeRulesResponse.TobaccoLimit;

import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;
import tools.jackson.databind.node.ArrayNode;
import tools.jackson.databind.node.ObjectNode;

class DutyFreeRulesServiceTest {

    private static final Resource KR_RULES = new ClassPathResource("duty-free/rules-kr.json");

    private final ObjectMapper objectMapper = JsonMapper.builder().build();

    @TempDir
    Path tempDir;

    @Test
    void 한국_규칙_파일은_공식_자료로_확인한_값을_담는다() {
        DutyFreeRulesResponse rules = service(KR_RULES).getRules("KR");

        assertThat(rules.country()).isEqualTo("KR");
        assertThat(rules.checkedDate()).isEqualTo(LocalDate.of(2026, 12, 4));
        assertThat(rules.currency()).isEqualTo("USD");

        // 관세법 시행규칙 제48조 제2항: 기본면세범위 미화 800달러, 국내 면세점 구매가격 공제
        assertThat(rules.basicAllowance().limitUsd()).isEqualByComparingTo("800");
        assertThat(rules.basicAllowance().includesDomesticDutyFreePurchases()).isTrue();

        // 제48조 제3항 표: 술 2L·400달러, 병 수 제한 없음
        assertThat(rules.liquor().maxTotalLiters()).isEqualByComparingTo("2");
        assertThat(rules.liquor().maxTotalUsd()).isEqualByComparingTo("400");
        assertThat(rules.liquor().maxBottles()).isNull();
        assertThat(rules.liquor().wholeItemTaxedWhenExceeded()).isTrue();

        // 담배는 종류별 수량이고 한 종류만 면세
        assertThat(rules.tobacco().singleTypeOnly()).isTrue();
        assertThat(rules.tobacco().types())
            .extracting(TobaccoLimit::type, limit -> limit.quantity().intValue(), TobaccoLimit::unit)
            .containsExactly(
                tuple("CIGARETTE", 200, "STICK"),
                tuple("CIGAR", 50, "STICK"),
                tuple("HEATED_TOBACCO", 200, "STICK"),
                tuple("NICOTINE_LIQUID", 20, "MILLILITER"),
                tuple("E_CIGARETTE_OTHER", 110, "GRAM"),
                tuple("OTHER_TOBACCO", 250, "GRAM")
            );

        assertThat(rules.perfume().maxMilliliters()).isEqualByComparingTo("100");

        // 19세 미만(출생 연도 기준)은 술·담배 별도면세 없음. 향수는 제외 대상이 아니다.
        assertThat(rules.ageRestriction().minimumAge()).isEqualTo(19);
        assertThat(rules.ageRestriction().ageBasis()).isEqualTo("BIRTH_YEAR");
        assertThat(rules.ageRestriction().appliesTo()).containsExactly("LIQUOR", "TOBACCO");

        // 관세법 제96조 제2항: 관세의 30%, 20만원 한도
        assertThat(rules.selfReport().reductionRate()).isEqualByComparingTo("0.30");
        assertThat(rules.selfReport().maxReductionKrw()).isEqualByComparingTo("200000");

        // 시행령 별표 2 제4호: 일반 물품 간이세율 15%(앱 예시 20%와 다름)
        assertThat(rules.simplifiedTaxRates().generalRate()).isEqualByComparingTo("0.15");
        assertThat(rules.simplifiedTaxRates().generalRateExcludedCategories())
            .contains("LIQUOR", "TOBACCO");

        // 시행령 별표 2 제1호·제3호 품목별 간이세율
        assertThat(rules.simplifiedTaxRates().categoryRates())
            .extracting(CategoryRate::category, CategoryRate::rate, CategoryRate::baseAmountKrw, CategoryRate::thresholdKrw)
            .usingComparatorForType(BigDecimal::compareTo, BigDecimal.class)
            .containsExactly(
                tuple("GAMING_MACHINE", new BigDecimal("0.47"), null, null),
                tuple("JEWELRY_PRECIOUS_METAL", new BigDecimal("0.45"), new BigDecimal("721200"), new BigDecimal("4808000")),
                tuple("LUXURY_WATCH_BAG", new BigDecimal("0.45"), new BigDecimal("288450"), new BigDecimal("1923000")),
                tuple("FUR_PRODUCT", new BigDecimal("0.19"), null, null),
                tuple("LEATHER_TEXTILE_FOOTWEAR", new BigDecimal("0.18"), null, null),
                tuple("DEER_ANTLER", new BigDecimal("0.21"), null, null)
            );

        // 관세청 안내: 농축수산물 품목당 5kg, 총 40kg, 10만원
        assertThat(rules.agriculturalProducts().maxKgPerItem()).isEqualByComparingTo("5");
        assertThat(rules.agriculturalProducts().maxTotalKg()).isEqualByComparingTo("40");
        assertThat(rules.agriculturalProducts().maxTotalPriceKrw()).isEqualByComparingTo("100000");
        assertThat(rules.agriculturalProducts().countsTowardBasicAllowance()).isTrue();

        // 관세청 안내: 미신고 가산세 40%, 2년 안 2회 이상 60%
        assertThat(rules.undeclaredPenalty().rate()).isEqualByComparingTo("0.40");
        assertThat(rules.undeclaredPenalty().repeatRate()).isEqualByComparingTo("0.60");
    }

    @Test
    void 모든_요청이_함께_쓰는_응답의_목록은_바꿀_수_없다() {
        DutyFreeRulesResponse rules = service(KR_RULES).getRules("KR");

        assertThatThrownBy(() -> rules.notes().add("x")).isInstanceOf(UnsupportedOperationException.class);
        assertThatThrownBy(() -> rules.sources().clear()).isInstanceOf(UnsupportedOperationException.class);
        assertThatThrownBy(() -> rules.basicAllowance().sourceIds().add("x"))
            .isInstanceOf(UnsupportedOperationException.class);
        assertThatThrownBy(() -> rules.ageRestriction().appliesTo().add("PERFUME"))
            .isInstanceOf(UnsupportedOperationException.class);
        assertThatThrownBy(() -> rules.tobacco().types().remove(0))
            .isInstanceOf(UnsupportedOperationException.class);
        assertThatThrownBy(() -> rules.simplifiedTaxRates().categoryRates().clear())
            .isInstanceOf(UnsupportedOperationException.class);
        assertThatThrownBy(() -> rules.simplifiedTaxRates().generalRateExcludedCategories().clear())
            .isInstanceOf(UnsupportedOperationException.class);
    }

    @Test
    void 모든_항목의_출처는_sources에_있다() {
        DutyFreeRulesResponse rules = service(KR_RULES).getRules("KR");
        Set<String> ids = rules.sources().stream()
            .map(DutyFreeRulesResponse.Source::id)
            .collect(Collectors.toSet());

        assertThat(ids).containsAll(rules.basicAllowance().sourceIds());
        assertThat(ids).containsAll(rules.selfReport().sourceIds());
        assertThat(ids).containsAll(rules.simplifiedTaxRates().sourceIds());
        assertThat(rules.sources()).allSatisfy(source -> {
            assertThat(source.url()).startsWith("https://");
            assertThat(source.version()).isNotBlank();
            assertThat(source.checkedDate()).isNotNull();
        });
    }

    @Test
    void 나라_코드는_대소문자를_가리지_않는다() {
        assertThat(service(KR_RULES).getRules("kr").country()).isEqualTo("KR");
    }

    @Test
    void 규칙이_없는_나라는_DUTY_FREE_COUNTRY_NOT_SUPPORTED를_던진다() {
        DutyFreeRulesService service = service(KR_RULES);

        assertThatThrownBy(() -> service.getRules("JP"))
            .isInstanceOf(BusinessException.class)
            .extracting(exception -> ((BusinessException) exception).getErrorCode())
            .isEqualTo(ErrorCode.DUTY_FREE_COUNTRY_NOT_SUPPORTED);
    }

    @Test
    void 없는_출처를_가리키면_서버를_띄우지_않는다() throws IOException {
        Resource broken = modified(root -> ((ArrayNode) root.get("basicAllowance").get("sourceIds")).add("missing"));

        assertThatThrownBy(() -> service(broken))
            .isInstanceOf(IllegalStateException.class)
            .hasMessageContaining("basicAllowance.sourceIds가 없는 출처를 가리킵니다: missing");
    }

    @Test
    void 한도가_0이하이면_서버를_띄우지_않는다() throws IOException {
        Resource broken = modified(root -> ((ObjectNode) root.get("liquor")).put("maxTotalUsd", BigDecimal.ZERO));

        assertThatThrownBy(() -> service(broken))
            .isInstanceOf(IllegalStateException.class)
            .hasMessageContaining("liquor.maxTotalUsd");
    }

    @Test
    void 비율이_1을_넘으면_서버를_띄우지_않는다() throws IOException {
        Resource broken = modified(root -> ((ObjectNode) root.get("selfReport")).put("reductionRate", 30));

        assertThatThrownBy(() -> service(broken))
            .isInstanceOf(IllegalStateException.class)
            .hasMessageContaining("selfReport.reductionRate");
    }

    @Test
    void 항목이_null이면_서버를_띄우지_않는다() throws IOException {
        Resource broken = modified(root -> root.putNull("perfume"));

        assertThatThrownBy(() -> service(broken))
            .isInstanceOf(IllegalStateException.class)
            .hasMessageContaining("perfume이 없습니다");
    }

    @Test
    void 항목_키가_빠지면_읽기에서_서버를_띄우지_않는다() throws IOException {
        // 값이 없는 필드도 null로 적어야 한다(엄격 읽기: FAIL_ON_MISSING_CREATOR_PROPERTIES).
        Resource broken = modified(root -> root.remove("perfume"));

        assertThatThrownBy(() -> service(broken))
            .isInstanceOf(IllegalStateException.class)
            .hasMessageContaining("면세 규칙 파일을 읽지 못했습니다")
            .rootCause()
            .hasMessageContaining("perfume");
    }

    @Test
    void 같은_나라_파일이_두_개면_서버를_띄우지_않는다() {
        assertThatThrownBy(() -> service(KR_RULES, KR_RULES))
            .isInstanceOf(IllegalStateException.class)
            .hasMessageContaining("중복");
    }

    @Test
    void 읽을_수_없는_파일이면_서버를_띄우지_않는다() {
        Resource missing = new FileSystemResource(tempDir.resolve("none.json"));

        assertThatThrownBy(() -> service(missing))
            .isInstanceOf(IllegalStateException.class)
            .hasMessageContaining("읽지 못했습니다");
    }

    private DutyFreeRulesService service(Resource... locations) {
        return new DutyFreeRulesService(objectMapper, locations);
    }

    private Resource modified(Consumer<ObjectNode> change) throws IOException {
        ObjectNode root;
        try (var input = KR_RULES.getInputStream()) {
            root = (ObjectNode) objectMapper.readTree(input);
        }
        change.accept(root);
        Path file = tempDir.resolve("rules.json");
        Files.writeString(file, objectMapper.writeValueAsString(root));
        return new FileSystemResource(file);
    }
}
