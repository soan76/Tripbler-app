package com.tripbler.backend.dutyfree.service;

import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.function.Consumer;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.core.io.ClassPathResource;
import org.springframework.core.io.FileSystemResource;
import org.springframework.core.io.Resource;

import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;
import tools.jackson.databind.node.ArrayNode;
import tools.jackson.databind.node.ObjectNode;

// 잘못된 규칙 파일이면 NPE가 아니라 "면세 규칙 파일이 잘못되었습니다(위치): …"로 시작이 멈추는지 확인한다.
class DutyFreeRulesFileValidationTest {

    private static final Resource KR_RULES = new ClassPathResource("duty-free/rules-kr.json");
    private static final String INVALID = "면세 규칙 파일이 잘못되었습니다";

    private final ObjectMapper objectMapper = JsonMapper.builder().build();

    @TempDir
    Path tempDir;

    @Test
    void ageBasis가_null이면_검사_메시지로_실패한다() throws IOException {
        assertInvalid(root -> obj(root, "ageRestriction").putNull("ageBasis"),
            "ageRestriction.ageBasis를 알 수 없습니다");
    }

    @Test
    void 담배_unit이_null이면_검사_메시지로_실패한다() throws IOException {
        assertInvalid(root -> tobaccoType(root, 0).putNull("unit"),
            "tobacco.CIGARETTE.unit을 알 수 없습니다");
    }

    @Test
    void 알_수_없는_담배_unit이면_실패한다() throws IOException {
        assertInvalid(root -> tobaccoType(root, 0).put("unit", "PACK"),
            "tobacco.CIGARETTE.unit을 알 수 없습니다");
    }

    @Test
    void 알_수_없는_담배_type이면_실패한다() throws IOException {
        assertInvalid(root -> tobaccoType(root, 0).put("type", "PIPE"),
            "tobacco.types의 type을 알 수 없습니다: PIPE");
    }

    @Test
    void 담배_type이_중복되면_실패한다() throws IOException {
        assertInvalid(root -> tobaccoType(root, 1).put("type", "CIGARETTE"),
            "tobacco.types가 중복되었습니다: CIGARETTE");
    }

    @Test
    void appliesTo에_null이_있으면_검사_메시지로_실패한다() throws IOException {
        assertInvalid(root -> arr(obj(root, "ageRestriction"), "appliesTo").addNull(),
            "ageRestriction.appliesTo에 알 수 없는 값이 있습니다: null");
    }

    @Test
    void appliesTo에_향수가_있으면_실패한다() throws IOException {
        assertInvalid(root -> arr(obj(root, "ageRestriction"), "appliesTo").add("PERFUME"),
            "ageRestriction.appliesTo에 알 수 없는 값이 있습니다: PERFUME");
    }

    @Test
    void 알_수_없는_간이세율_category이면_실패한다() throws IOException {
        assertInvalid(root -> categoryRate(root, 0).put("category", "CAMERA"),
            "simplifiedTaxRates.categoryRates의 category를 알 수 없습니다: CAMERA");
    }

    @Test
    void 간이세율_category가_중복되면_실패한다() throws IOException {
        assertInvalid(root -> categoryRate(root, 1).put("category", "GAMING_MACHINE"),
            "simplifiedTaxRates.categoryRates가 중복되었습니다: GAMING_MACHINE");
    }

    @Test
    void 간이세율_categoryRates가_비어_있으면_실패한다() throws IOException {
        assertInvalid(root -> arr(obj(root, "simplifiedTaxRates"), "categoryRates").removeAll(),
            "simplifiedTaxRates.categoryRates가 없습니다");
    }

    @Test
    void baseAmountKrw와_thresholdKrw_중_하나만_있으면_실패한다() throws IOException {
        assertInvalid(root -> categoryRate(root, 1).putNull("thresholdKrw"),
            "JEWELRY_PRECIOUS_METAL의 baseAmountKrw와 thresholdKrw는 함께 있어야 합니다");
    }

    @Test
    void 일반세율_제외_품목에_null이_있으면_실패한다() throws IOException {
        assertInvalid(root -> arr(obj(root, "simplifiedTaxRates"), "generalRateExcludedCategories").addNull(),
            "simplifiedTaxRates.generalRateExcludedCategories에 알 수 없는 값이 있습니다: null");
    }

    @Test
    void 일반세율_제외_품목을_알_수_없으면_실패한다() throws IOException {
        assertInvalid(root -> arr(obj(root, "simplifiedTaxRates"), "generalRateExcludedCategories").add("WINE"),
            "simplifiedTaxRates.generalRateExcludedCategories에 알 수 없는 값이 있습니다: WINE");
    }

    @Test
    void notes에_null이나_빈_문자열이_있으면_실패한다() throws IOException {
        assertInvalid(root -> arr(root, "notes").addNull(), "notes에 빈 값이 있습니다");
        assertInvalid(root -> arr(root, "notes").add(" "), "notes에 빈 값이 있습니다");
    }

    @Test
    void sourceIds에_null이_있으면_실패한다() throws IOException {
        assertInvalid(root -> arr(obj(root, "perfume"), "sourceIds").addNull(),
            "perfume.sourceIds가 없는 출처를 가리킵니다: null");
    }

    @Test
    void sources의_id가_중복되면_실패한다() throws IOException {
        assertInvalid(root -> source(root, 1).put("id", "customs-rule-48"),
            "sources의 id가 중복되었습니다: customs-rule-48");
    }

    @Test
    void sources의_url이_https가_아니면_실패한다() throws IOException {
        assertInvalid(root -> source(root, 0).put("url", "http://www.law.go.kr"),
            "sources.customs-rule-48.url은 https 주소여야 합니다");
    }

    @Test
    void maxBottles가_0이하이면_실패한다() throws IOException {
        assertInvalid(root -> obj(root, "liquor").put("maxBottles", 0),
            "liquor.maxBottles는 없거나 0보다 커야 합니다");
    }

    @Test
    void country_형식이_틀리면_실패한다() throws IOException {
        assertInvalid(root -> root.put("country", "kr"), "country는 영문 대문자 2자리여야 합니다");
    }

    @Test
    void currency가_USD가_아니면_실패한다() throws IOException {
        assertInvalid(root -> root.put("currency", "KRW"), "currency는 USD여야 합니다");
    }

    @Test
    void checkedDate가_출처의_마지막_확인일과_다르면_실패한다() throws IOException {
        assertInvalid(root -> source(root, 0).put("checkedDate", "2026-12-05"),
            "checkedDate는 sources[].checkedDate 중 가장 늦은 날(2026-12-05)과 같아야 합니다");
    }

    @Test
    void rulesVersion이_checkedDate와_다르면_실패한다() throws IOException {
        assertInvalid(root -> root.put("rulesVersion", "KR-2026-12-01"),
            "rulesVersion은 KR-2026-12-04여야 합니다");
    }

    @Test
    void 알_수_없는_필드가_있으면_읽기에서_실패한다() throws IOException {
        assertUnreadable(root -> obj(root, "tobacco").put("singleTypOnly", true));
    }

    @Test
    void boolean_필드가_빠지면_읽기에서_실패한다() throws IOException {
        assertUnreadable(root -> obj(root, "tobacco").remove("singleTypeOnly"));
    }

    @Test
    void boolean_필드가_null이면_읽기에서_실패한다() throws IOException {
        assertUnreadable(root -> obj(root, "basicAllowance").putNull("includesDomesticDutyFreePurchases"));
    }

    @Test
    void int_필드가_빠지면_읽기에서_실패한다() throws IOException {
        assertUnreadable(root -> obj(root, "ageRestriction").remove("minimumAge"));
    }

    @Test
    void 규칙_파일_목록이_비어_있으면_서버를_띄우지_않는다() {
        assertThatThrownBy(() -> new DutyFreeRulesService(objectMapper, new Resource[0]))
            .isInstanceOf(IllegalStateException.class)
            .hasMessage("면세 규칙 파일이 없습니다.");
    }

    private void assertInvalid(Consumer<ObjectNode> change, String message) throws IOException {
        Resource broken = modified(change);

        assertThatThrownBy(() -> new DutyFreeRulesService(objectMapper, new Resource[] {broken}))
            .isInstanceOf(IllegalStateException.class)
            .hasMessageStartingWith(INVALID)
            .hasMessageContaining(message);
    }

    private void assertUnreadable(Consumer<ObjectNode> change) throws IOException {
        Resource broken = modified(change);

        assertThatThrownBy(() -> new DutyFreeRulesService(objectMapper, new Resource[] {broken}))
            .isInstanceOf(IllegalStateException.class)
            .hasMessageContaining("면세 규칙 파일을 읽지 못했습니다");
    }

    private Resource modified(Consumer<ObjectNode> change) throws IOException {
        ObjectNode root;
        try (var input = KR_RULES.getInputStream()) {
            root = (ObjectNode) objectMapper.readTree(input);
        }
        change.accept(root);
        Path file = Files.createTempFile(tempDir, "rules", ".json");
        Files.writeString(file, objectMapper.writeValueAsString(root));
        return new FileSystemResource(file);
    }

    private static ObjectNode obj(ObjectNode parent, String field) {
        return (ObjectNode) parent.get(field);
    }

    private static ArrayNode arr(ObjectNode parent, String field) {
        return (ArrayNode) parent.get(field);
    }

    private static ObjectNode tobaccoType(ObjectNode root, int index) {
        return (ObjectNode) arr(obj(root, "tobacco"), "types").get(index);
    }

    private static ObjectNode categoryRate(ObjectNode root, int index) {
        return (ObjectNode) arr(obj(root, "simplifiedTaxRates"), "categoryRates").get(index);
    }

    private static ObjectNode source(ObjectNode root, int index) {
        return (ObjectNode) arr(root, "sources").get(index);
    }
}
