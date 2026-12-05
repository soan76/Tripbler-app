package com.tripbler.backend.schedule.controller;

import static org.hamcrest.Matchers.nullValue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Instant;
import java.util.List;
import java.util.UUID;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.tripbler.backend.common.config.SecurityConfig;
import com.tripbler.backend.common.exception.GlobalExceptionHandler;
import com.tripbler.backend.common.security.CustomAccessDeniedHandler;
import com.tripbler.backend.common.security.CustomAuthenticationEntryPoint;
import com.tripbler.backend.schedule.dto.ScheduleBackupCreateRequest;
import com.tripbler.backend.schedule.dto.ScheduleBackupCreateResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupListResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupSummary;
import com.tripbler.backend.schedule.service.ScheduleBackupCreateSlots;
import com.tripbler.backend.schedule.service.ScheduleBackupService;

// 기록 이름(label) 요청 검증과 응답 필드. 본문 읽기(ScheduleBackupRequestReader)는 실제 빈이다.
@WebMvcTest(controllers = ScheduleBackupController.class)
@Import({
    ScheduleBackupRequestReader.class,
    ScheduleBackupCreateSlots.class,
    GlobalExceptionHandler.class,
    SecurityConfig.class,
    CustomAuthenticationEntryPoint.class,
    CustomAccessDeniedHandler.class
})
class ScheduleBackupLabelControllerTest {

    private static final String PATH = "/api/v1/schedule-backups";
    private static final String LABEL = "오사카 · 3/2~3/5";
    private static final UUID REQUEST_ID = UUID.fromString("8d3e1b2c-4a5f-4e6d-8c7b-9a0f1e2d3c4b");
    private static final UUID BACKUP_ID = UUID.fromString("4f0c2a6e-3b8d-4c1a-9e57-1f2d3c4b5a69");

    @Autowired
    private MockMvc mockMvc;

    @MockitoBean
    private ScheduleBackupService service;

    @MockitoBean
    private JwtDecoder jwtDecoder;

    private static String body(String labelJson) {
        return "{\"requestId\":\"" + REQUEST_ID + "\",\"schemaVersion\":3,\"payload\":\"{}\""
            + (labelJson == null ? "" : ",\"label\":" + labelJson) + "}";
    }

    private static ScheduleBackupSummary summary(UUID backupId, String label) {
        return new ScheduleBackupSummary(backupId, Instant.parse("2026-12-05T10:00:00Z"), 3, 1, 0, 100, null, label);
    }

    private void expectInvalid(String labelJson) throws Exception {
        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content(body(labelJson)))
            .andExpect(status().isBadRequest())
            .andExpect(jsonPath("$.code").value("INVALID_SCHEDULE_BACKUP"));
    }

    @Test
    void 이름이_61자_빈_문자열_공백뿐_숫자면_400이고_만들지_않는다() throws Exception {
        expectInvalid("\"" + "가".repeat(61) + "\"");
        expectInvalid("\"\"");
        expectInvalid("\"   \"");
        expectInvalid("42");

        verify(service, never()).create(any(), any());
    }

    @Test
    void 이름에_제어_줄_구분_문자_짝_없는_서로게이트가_있거나_보이는_글자가_없으면_400이고_만들지_않는다() throws Exception {
        expectInvalid("\"도쿄\\n오사카\"");
        expectInvalid("\"도쿄\\u2028오사카\"");
        expectInvalid("\"\\u200B\"");
        expectInvalid("\"\\u200D\\u200C\"");
        expectInvalid("\"도쿄\\uD800\"");
        expectInvalid("\"\\u3164\"");
        expectInvalid("\"\\u00A0 \"");

        verify(service, never()).create(any(), any());
    }

    @Test
    void 이모지_이음_시퀀스가_든_이름은_201로_그대로_넘긴다() throws Exception {
        String label = "가족 \uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC67";
        when(service.create(eq("7"), any())).thenReturn(new ScheduleBackupService.CreateResult(
            new ScheduleBackupCreateResponse(summary(BACKUP_ID, label), null), true));

        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content(body("\"" + label + "\"")))
            .andExpect(status().isCreated())
            .andExpect(jsonPath("$.backup.label").value(label));

        verify(service).create("7", new ScheduleBackupCreateRequest(REQUEST_ID, 3, "{}", null, label));
    }

    @Test
    void 이름이_없으면_201이고_이름_없이_만든다() throws Exception {
        when(service.create(eq("7"), any())).thenReturn(new ScheduleBackupService.CreateResult(
            new ScheduleBackupCreateResponse(summary(BACKUP_ID, null), null), true));

        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content(body(null)))
            .andExpect(status().isCreated())
            .andExpect(jsonPath("$.backup.label").value(nullValue()));

        verify(service).create("7", new ScheduleBackupCreateRequest(REQUEST_ID, 3, "{}", null, null));
    }

    @Test
    void 이름을_주면_201이고_응답에_이름이_있다() throws Exception {
        when(service.create(eq("7"), any())).thenReturn(new ScheduleBackupService.CreateResult(
            new ScheduleBackupCreateResponse(summary(BACKUP_ID, LABEL), null), true));

        mockMvc.perform(post(PATH).with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content(body("\"" + LABEL + "\"")))
            .andExpect(status().isCreated())
            .andExpect(jsonPath("$.backup.label").value(LABEL));

        verify(service).create("7", new ScheduleBackupCreateRequest(REQUEST_ID, 3, "{}", null, LABEL));
    }

    @Test
    void 목록_항목에_이름이_있고_없으면_null이다() throws Exception {
        when(service.list("7")).thenReturn(new ScheduleBackupListResponse(50, 524288, List.of(
            summary(BACKUP_ID, LABEL), summary(UUID.randomUUID(), null))));

        mockMvc.perform(get(PATH).with(jwt().jwt(j -> j.subject("7"))))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.backups[0].label").value(LABEL))
            .andExpect(jsonPath("$.backups[1].label").value(nullValue()))
            .andExpect(jsonPath("$.backups[1].backupId").exists());
    }
}
