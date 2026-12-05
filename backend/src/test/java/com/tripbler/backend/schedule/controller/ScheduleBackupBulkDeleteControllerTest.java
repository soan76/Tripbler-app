package com.tripbler.backend.schedule.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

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
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;

import com.tripbler.backend.common.config.SecurityConfig;
import com.tripbler.backend.common.exception.GlobalExceptionHandler;
import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.security.CustomAccessDeniedHandler;
import com.tripbler.backend.common.security.CustomAuthenticationEntryPoint;
import com.tripbler.backend.schedule.service.ScheduleBackupCreateSlots;
import com.tripbler.backend.schedule.service.ScheduleBackupService;

// 여러 개 삭제(POST /api/v1/schedule-backups/delete). 실제 SecurityConfig와 본문 읽기 빈으로 확인한다.
@WebMvcTest(controllers = ScheduleBackupController.class)
@Import({
    ScheduleBackupRequestReader.class,
    ScheduleBackupCreateSlots.class,
    GlobalExceptionHandler.class,
    SecurityConfig.class,
    CustomAuthenticationEntryPoint.class,
    CustomAccessDeniedHandler.class
})
class ScheduleBackupBulkDeleteControllerTest {

    private static final String PATH = "/api/v1/schedule-backups/delete";
    private static final UUID ID_A = UUID.fromString("4f0c2a6e-3b8d-4c1a-9e57-1f2d3c4b5a69");
    private static final UUID ID_B = UUID.fromString("8d3e1b2c-4a5f-4e6d-8c7b-9a0f1e2d3c4b");

    @Autowired
    private MockMvc mockMvc;

    @MockitoBean
    private ScheduleBackupService service;

    @MockitoBean
    private JwtDecoder jwtDecoder;

    private static String body(Object... ids) {
        StringBuilder json = new StringBuilder("{\"backupIds\":[");
        for (int i = 0; i < ids.length; i++) {
            json.append(i == 0 ? "" : ",").append('"').append(ids[i]).append('"');
        }
        return json.append("]}").toString();
    }

    private static MockHttpServletRequestBuilder deleteMany(String json) {
        return post(PATH).with(jwt().jwt(j -> j.subject("7")))
            .contentType(MediaType.APPLICATION_JSON).content(json);
    }

    @Test
    void 토큰이_없으면_401이고_처리하지_않는다() throws Exception {
        mockMvc.perform(post(PATH).contentType(MediaType.APPLICATION_JSON).content(body(ID_A)))
            .andExpect(status().isUnauthorized());

        verifyNoInteractions(service);
    }

    @Test
    void 지운_id만_no_store로_돌려준다() throws Exception {
        when(service.deleteMany("7", List.of(ID_A, ID_B))).thenReturn(List.of(ID_A));

        mockMvc.perform(deleteMany(body(ID_A, ID_B)))
            .andExpect(status().isOk())
            .andExpect(header().string("Cache-Control", "no-store"))
            .andExpect(jsonPath("$.deletedIds.length()").value(1))
            .andExpect(jsonPath("$.deletedIds[0]").value(ID_A.toString()));
    }

    @Test
    void 지운_것이_없어도_200과_빈_목록() throws Exception {
        when(service.deleteMany(eq("7"), any())).thenReturn(List.of());

        mockMvc.perform(deleteMany(body(ID_A)))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.deletedIds").isEmpty());
    }

    @Test
    void 본문이_틀리면_400이고_서비스를_부르지_않는다() throws Exception {
        Object[] fiftyOne = new Object[51];
        for (int i = 0; i < fiftyOne.length; i++) {
            fiftyOne[i] = UUID.randomUUID();
        }
        List<String> invalidBodies = List.of(
            body(),
            body(fiftyOne),
            body(ID_A, ID_A),
            body("not-a-uuid"),
            "{}",
            "{\"backupIds\":\"" + ID_A + "\"}"
        );

        for (String json : invalidBodies) {
            mockMvc.perform(deleteMany(json))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.code").value("INVALID_SCHEDULE_BACKUP"));
        }
        verifyNoInteractions(service);
    }

    @Test
    void 한도를_넘으면_429와_Retry_After() throws Exception {
        when(service.deleteMany(eq("7"), any())).thenThrow(new TooManyRequestsException(42));

        mockMvc.perform(deleteMany(body(ID_A)))
            .andExpect(status().isTooManyRequests())
            .andExpect(header().string("Retry-After", "42"));

        verify(service).deleteMany("7", List.of(ID_A));
    }
}
