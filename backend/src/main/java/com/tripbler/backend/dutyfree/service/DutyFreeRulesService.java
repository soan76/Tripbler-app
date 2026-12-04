package com.tripbler.backend.dutyfree.service;

import java.io.IOException;
import java.io.InputStream;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.Resource;
import org.springframework.stereotype.Service;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.dutyfree.dto.DutyFreeRulesResponse;

import tools.jackson.databind.DeserializationFeature;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.ObjectReader;

/**
 * 나라별 입국 면세 규칙을 리소스 파일에서 읽어 둔다.
 *
 * <p>규칙 값은 코드에 두지 않고 {@code duty-free.rules.locations}의 JSON 파일로 관리한다.
 * 서버가 뜰 때 한 번 읽고 검사하며, 파일이 잘못되면 서버를 띄우지 않는다(틀린 기준을 내보내지 않기 위해).
 */
@Service
public class DutyFreeRulesService {

    private final Map<String, DutyFreeRulesResponse> rulesByCountry;

    public DutyFreeRulesService(
        ObjectMapper objectMapper,
        @Value("${duty-free.rules.locations:classpath:duty-free/rules-kr.json}")
        Resource[] locations
    ) {
        Map<String, DutyFreeRulesResponse> loaded = new LinkedHashMap<>();
        for (Resource location : locations) {
            DutyFreeRulesResponse rules = read(objectMapper, location);
            DutyFreeRulesValidator.validate(rules, location.getDescription());
            if (loaded.putIfAbsent(rules.country(), rules) != null) {
                throw new IllegalStateException(
                    "면세 규칙 나라가 중복되었습니다: " + rules.country()
                );
            }
        }
        if (loaded.isEmpty()) {
            throw new IllegalStateException("면세 규칙 파일이 없습니다.");
        }
        this.rulesByCountry = Collections.unmodifiableMap(loaded);
    }

    /** {@code country}(ISO 3166-1 alpha-2, 대소문자 무관)의 규칙. 없으면 404. */
    public DutyFreeRulesResponse getRules(String country) {
        DutyFreeRulesResponse rules = rulesByCountry.get(
            country.toUpperCase(Locale.ROOT)
        );
        if (rules == null) {
            throw new BusinessException(
                ErrorCode.DUTY_FREE_COUNTRY_NOT_SUPPORTED
            );
        }
        return rules;
    }

    /**
     * 주입된 mapper 설정(Boot는 알 수 없는 필드를 무시한다)과 상관없이 규칙 파일은 엄격하게 읽는다.
     * 오타 필드가 무시되거나, 빠진 필드가 null·false·0으로 조용히 채워지면 틀린 기준이 나가기 때문이다.
     * 값이 없는 필드도 {@code null}로 적어야 한다.
     */
    private static ObjectReader strictReader(ObjectMapper objectMapper) {
        return objectMapper.readerFor(DutyFreeRulesResponse.class).with(
            DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES,
            DeserializationFeature.FAIL_ON_NULL_FOR_PRIMITIVES,
            DeserializationFeature.FAIL_ON_MISSING_CREATOR_PROPERTIES,
            DeserializationFeature.FAIL_ON_TRAILING_TOKENS
        );
    }

    private static DutyFreeRulesResponse read(
        ObjectMapper objectMapper,
        Resource location
    ) {
        try (InputStream input = location.getInputStream()) {
            return strictReader(objectMapper).readValue(input);
        } catch (IOException | RuntimeException exception) {
            throw new IllegalStateException(
                "면세 규칙 파일을 읽지 못했습니다: " + location.getDescription(),
                exception
            );
        }
    }
}
