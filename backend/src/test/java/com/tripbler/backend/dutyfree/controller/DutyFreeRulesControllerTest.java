package com.tripbler.backend.dutyfree.controller;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.tripbler.backend.common.config.SecurityConfig;
import com.tripbler.backend.common.exception.GlobalExceptionHandler;
import com.tripbler.backend.common.security.CustomAccessDeniedHandler;
import com.tripbler.backend.common.security.CustomAuthenticationEntryPoint;
import com.tripbler.backend.dutyfree.service.DutyFreeRulesService;

// 실제 규칙 파일(resources/duty-free/rules-kr.json)과 실제 SecurityConfig로 응답 계약과 공개 여부를 확인한다.
@WebMvcTest(DutyFreeRulesController.class)
@Import({
    DutyFreeRulesService.class,
    SecurityConfig.class,
    CustomAuthenticationEntryPoint.class,
    CustomAccessDeniedHandler.class,
    GlobalExceptionHandler.class
})
class DutyFreeRulesControllerTest {

    @Autowired
    private MockMvc mockMvc;

    @MockitoBean
    private JwtDecoder jwtDecoder;

    @Test
    void 로그인_없이_한국_면세_규칙을_받는다() throws Exception {
        mockMvc.perform(get("/api/v1/duty-free/rules"))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.country").value("KR"))
            .andExpect(jsonPath("$.rulesVersion").value("KR-2026-12-04"))
            .andExpect(jsonPath("$.checkedDate").value("2026-12-04"))
            .andExpect(jsonPath("$.currency").value("USD"))
            .andExpect(jsonPath("$.basicAllowance.limitUsd").value(800))
            .andExpect(jsonPath("$.basicAllowance.includesDomesticDutyFreePurchases").value(true))
            .andExpect(jsonPath("$.liquor.maxTotalLiters").value(2))
            .andExpect(jsonPath("$.liquor.maxTotalUsd").value(400))
            .andExpect(jsonPath("$.liquor.maxBottles").isEmpty())
            .andExpect(jsonPath("$.tobacco.singleTypeOnly").value(true))
            .andExpect(jsonPath("$.tobacco.types[0].type").value("CIGARETTE"))
            .andExpect(jsonPath("$.tobacco.types[0].quantity").value(200))
            .andExpect(jsonPath("$.tobacco.types[0].unit").value("STICK"))
            .andExpect(jsonPath("$.perfume.maxMilliliters").value(100))
            .andExpect(jsonPath("$.ageRestriction.minimumAge").value(19))
            .andExpect(jsonPath("$.selfReport.reductionRate").value(0.30))
            .andExpect(jsonPath("$.selfReport.maxReductionKrw").value(200000))
            .andExpect(jsonPath("$.simplifiedTaxRates.generalRate").value(0.15))
            .andExpect(jsonPath("$.sources[0].id").value("customs-rule-48"))
            .andExpect(jsonPath("$.sources[0].checkedDate").value("2026-12-04"))
            .andExpect(jsonPath("$.krwPerUsd").doesNotExist());
    }

    @Test
    void 나라_코드는_소문자도_받는다() throws Exception {
        mockMvc.perform(get("/api/v1/duty-free/rules").param("country", "kr"))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.country").value("KR"));
    }

    @Test
    void 규칙이_없는_나라는_404를_반환한다() throws Exception {
        mockMvc.perform(get("/api/v1/duty-free/rules").param("country", "JP"))
            .andExpect(status().isNotFound())
            .andExpect(jsonPath("$.status").value(404))
            .andExpect(jsonPath("$.code").value("DUTY_FREE_COUNTRY_NOT_SUPPORTED"))
            .andExpect(jsonPath("$.message").value("면세 규칙을 제공하지 않는 나라입니다."))
            .andExpect(jsonPath("$.path").value("/api/v1/duty-free/rules"));
    }

    @Test
    void 나라_코드_형식이_틀리면_400을_반환한다() throws Exception {
        mockMvc.perform(get("/api/v1/duty-free/rules").param("country", "KOR"))
            .andExpect(status().isBadRequest())
            .andExpect(jsonPath("$.status").value(400))
            .andExpect(jsonPath("$.code").value("INVALID_REQUEST"))
            .andExpect(jsonPath("$.message").value("나라 코드는 KR처럼 영문 2자리여야 합니다."))
            .andExpect(jsonPath("$.path").value("/api/v1/duty-free/rules"));
    }

    @Test
    void 나라_코드에_숫자가_있으면_400을_반환한다() throws Exception {
        mockMvc.perform(get("/api/v1/duty-free/rules").param("country", "K1"))
            .andExpect(status().isBadRequest())
            .andExpect(jsonPath("$.code").value("INVALID_REQUEST"));
    }

    @Test
    void 빈_나라_코드는_기본값_KR로_처리한다() throws Exception {
        // Spring @RequestParam(defaultValue)는 빈 값(country=)도 빠진 것으로 보고 기본값을 쓴다.
        mockMvc.perform(get("/api/v1/duty-free/rules").param("country", ""))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.country").value("KR"));
    }

    @Test
    void GET_외의_메서드는_405를_반환한다() throws Exception {
        mockMvc.perform(post("/api/v1/duty-free/rules"))
            .andExpect(status().isMethodNotAllowed())
            .andExpect(jsonPath("$.status").value(405))
            .andExpect(jsonPath("$.code").value("METHOD_NOT_ALLOWED"));
    }
}
