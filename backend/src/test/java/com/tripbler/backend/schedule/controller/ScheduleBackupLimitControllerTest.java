package com.tripbler.backend.schedule.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.when;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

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
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.GlobalExceptionHandler;
import com.tripbler.backend.common.security.CustomAccessDeniedHandler;
import com.tripbler.backend.common.security.CustomAuthenticationEntryPoint;
import com.tripbler.backend.schedule.service.ScheduleBackupCreateSlots;
import com.tripbler.backend.schedule.service.ScheduleBackupService;

// 서버 저장 개수 한도(50개) 도달 시 만들기가 409로 답하는지 확인한다.
@WebMvcTest(controllers = ScheduleBackupController.class)
@Import({
    ScheduleBackupRequestReader.class,
    ScheduleBackupCreateSlots.class,
    GlobalExceptionHandler.class,
    SecurityConfig.class,
    CustomAuthenticationEntryPoint.class,
    CustomAccessDeniedHandler.class
})
class ScheduleBackupLimitControllerTest {

    private static final String BODY = "{\"requestId\":\"" + UUID.randomUUID()
        + "\",\"schemaVersion\":3,\"payload\":\"{}\"}";

    @Autowired
    private MockMvc mockMvc;

    @MockitoBean
    private ScheduleBackupService service;

    @MockitoBean
    private JwtDecoder jwtDecoder;

    @Test
    void 이미_50개면_만들기는_409() throws Exception {
        when(service.create(any(), any()))
            .thenThrow(new BusinessException(ErrorCode.SCHEDULE_BACKUP_LIMIT_REACHED));

        mockMvc.perform(post("/api/v1/schedule-backups").with(jwt().jwt(j -> j.subject("7")))
                .contentType(MediaType.APPLICATION_JSON).content(BODY))
            .andExpect(status().isConflict())
            .andExpect(jsonPath("$.code").value("SCHEDULE_BACKUP_LIMIT_REACHED"));
    }
}
