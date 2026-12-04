package com.tripbler.backend.dutyfree.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.function.Consumer;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.boot.autoconfigure.AutoConfigurations;
import org.springframework.boot.jackson.autoconfigure.JacksonAutoConfiguration;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;
import org.springframework.core.io.ClassPathResource;
import org.springframework.core.io.FileSystemResource;
import org.springframework.core.io.Resource;

import tools.jackson.databind.DeserializationFeature;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.node.ObjectNode;

// 운영과 같은 Boot 자동 설정 ObjectMapper(알 수 없는 필드를 무시하는 설정)로도 규칙 파일은 엄격하게 읽히는지 확인한다.
class DutyFreeRulesBootMapperTest {

    private static final Resource KR_RULES = new ClassPathResource("duty-free/rules-kr.json");

    private final ApplicationContextRunner contextRunner = new ApplicationContextRunner()
        .withConfiguration(AutoConfigurations.of(JacksonAutoConfiguration.class));

    @TempDir
    Path tempDir;

    @Test
    void Boot_mapper는_알_수_없는_필드를_무시하는_설정이다() {
        contextRunner.run(context -> {
            ObjectMapper mapper = context.getBean(ObjectMapper.class);

            assertThat(mapper.isEnabled(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES)).isFalse();
        });
    }

    @Test
    void Boot_mapper로_한국_규칙_파일을_읽는다() {
        contextRunner.run(context -> {
            DutyFreeRulesService service = new DutyFreeRulesService(
                context.getBean(ObjectMapper.class), new Resource[] {KR_RULES});

            assertThat(service.getRules("KR").tobacco().singleTypeOnly()).isTrue();
            assertThat(service.getRules("KR").ageRestriction().minimumAge()).isEqualTo(19);
        });
    }

    @Test
    void Boot_mapper에서도_오타_필드는_실패한다() {
        // 오타가 무시되면 maxBottles=null(병 수 제한 없음)로 조용히 바뀐다.
        assertUnreadableWithBootMapper(root -> {
            ObjectNode liquor = (ObjectNode) root.get("liquor");
            liquor.remove("maxBottles");
            liquor.put("maxBotles", 2);
        });
    }

    @Test
    void Boot_mapper에서도_알_수_없는_필드는_실패한다() {
        assertUnreadableWithBootMapper(root -> ((ObjectNode) root.get("tobacco")).put("singleTypOnly", true));
    }

    @Test
    void Boot_mapper에서도_빠진_boolean은_실패한다() {
        assertUnreadableWithBootMapper(root -> ((ObjectNode) root.get("liquor")).remove("wholeItemTaxedWhenExceeded"));
    }

    @Test
    void Boot_mapper에서도_null_boolean은_실패한다() {
        assertUnreadableWithBootMapper(root ->
            ((ObjectNode) root.get("agriculturalProducts")).putNull("countsTowardBasicAllowance"));
    }

    @Test
    void Boot_mapper에서도_빠진_int는_실패한다() {
        assertUnreadableWithBootMapper(root -> ((ObjectNode) root.get("ageRestriction")).remove("minimumAge"));
    }

    private void assertUnreadableWithBootMapper(Consumer<ObjectNode> change) {
        contextRunner.run(context -> {
            ObjectMapper mapper = context.getBean(ObjectMapper.class);
            Resource broken = modified(mapper, change);

            assertThatThrownBy(() -> new DutyFreeRulesService(mapper, new Resource[] {broken}))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("면세 규칙 파일을 읽지 못했습니다");
        });
    }

    private Resource modified(ObjectMapper mapper, Consumer<ObjectNode> change) throws IOException {
        ObjectNode root;
        try (var input = KR_RULES.getInputStream()) {
            root = (ObjectNode) mapper.readTree(input);
        }
        change.accept(root);
        Path file = Files.createTempFile(tempDir, "rules", ".json");
        Files.writeString(file, mapper.writeValueAsString(root));
        return new FileSystemResource(file);
    }
}
