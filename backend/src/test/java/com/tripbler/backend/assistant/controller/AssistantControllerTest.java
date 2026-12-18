package com.tripbler.backend.assistant.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import com.tripbler.backend.assistant.dto.AssistantMessageResponse;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse.TemplateMessage;
import com.tripbler.backend.assistant.service.AssistantService;
import com.tripbler.backend.common.config.SecurityConfig;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.GlobalExceptionHandler;
import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.security.CustomAccessDeniedHandler;
import com.tripbler.backend.common.security.CustomAuthenticationEntryPoint;

// 실제 SecurityConfig로 집사 API의 인증 규칙과 HTTP 오류 형식을 확인한다(계약 8절).
@WebMvcTest(AssistantController.class)
@Import({
    SecurityConfig.class,
    CustomAuthenticationEntryPoint.class,
    CustomAccessDeniedHandler.class,
    GlobalExceptionHandler.class,
    AssistantRequestReader.class
})
class AssistantControllerTest {

    private static final String REQUEST_ID = "6f1c2a3b-4d5e-4f60-8a71-9b2c3d4e5f60";
    private static final String BODY = """
        {"requestId":"%s","conversationId":null,"actionsVersion":1,
         "input":{"type":"text","text":"오사카역 근처 카페 찾아줘"},
         "context":{"preferredCurrency":"KRW","travelCountries":["JP"],"map":null},
         "lastActionResults":[]}
        """.formatted(REQUEST_ID);

    @Autowired
    private MockMvc mockMvc;

    @MockitoBean
    private AssistantService assistantService;

    @MockitoBean
    private JwtDecoder jwtDecoder;

    private static AssistantMessageResponse greeting() {
        return new AssistantMessageResponse(REQUEST_ID, "c_1", 1L, 1, "completed", null, null,
            new TemplateMessage("greeting.default", Map.of()), List.of(), null);
    }

    // ---- 인증 ----

    @Test
    void 토큰_없이_메시지를_보내면_401이다() throws Exception {
        mockMvc.perform(post("/api/v1/assistant/messages").contentType(MediaType.APPLICATION_JSON).content(BODY))
            .andExpect(status().isUnauthorized())
            .andExpect(jsonPath("$.code").value("UNAUTHORIZED"))
            .andExpect(jsonPath("$.path").value("/api/v1/assistant/messages"));
        verifyNoInteractions(assistantService);
    }

    @Test
    void 토큰_없이_취소하면_401이다() throws Exception {
        mockMvc.perform(post("/api/v1/assistant/requests/" + REQUEST_ID + "/cancel"))
            .andExpect(status().isUnauthorized());
        verifyNoInteractions(assistantService);
    }

    @Test
    void 토큰_없이_대화를_지우면_401이다() throws Exception {
        mockMvc.perform(delete("/api/v1/assistant/conversations/c_1"))
            .andExpect(status().isUnauthorized());
        verifyNoInteractions(assistantService);
    }

    @Test
    void 아래_경로도_로그인이_필요하다() throws Exception {
        mockMvc.perform(post("/api/v1/assistant/unknown"))
            .andExpect(status().isUnauthorized());
        mockMvc.perform(post("/api/v1/assistant"))
            .andExpect(status().isUnauthorized());
    }

    // ---- 성공 ----

    @Test
    void 메시지를_보내면_JWT_사용자로_처리하고_모든_필드를_항상_담는다() throws Exception {
        when(assistantService.handleMessage(eq("user-1"), anyString(), any(), anyString())).thenReturn(greeting());

        mockMvc.perform(post("/api/v1/assistant/messages").with(jwt().jwt(token -> token.subject("user-1")))
                .contentType(MediaType.APPLICATION_JSON).content(BODY))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.status").value("completed"))
            .andExpect(jsonPath("$.message.templateId").value("greeting.default"))
            .andExpect(jsonPath("$.errorCode").value((Object) null))
            .andExpect(jsonPath("$.retryAfterSeconds").value((Object) null))
            .andExpect(jsonPath("$.pending").value((Object) null))
            .andExpect(jsonPath("$.actions").isArray());
    }

    @Test
    void 취소와_삭제는_204다() throws Exception {
        mockMvc.perform(post("/api/v1/assistant/requests/" + REQUEST_ID + "/cancel")
                .with(jwt().jwt(token -> token.subject("user-1"))))
            .andExpect(status().isNoContent());
        mockMvc.perform(delete("/api/v1/assistant/conversations/c_1").with(jwt().jwt(token -> token.subject("user-1"))))
            .andExpect(status().isNoContent());

        verify(assistantService).cancel("user-1", REQUEST_ID);
        verify(assistantService).deleteConversation("user-1", "c_1");
    }

    // ---- 오류 ----

    @Test
    void 형식이_틀린_ID는_400이다() throws Exception {
        mockMvc.perform(post("/api/v1/assistant/requests/not-a-uuid/cancel").with(jwt()))
            .andExpect(status().isBadRequest())
            .andExpect(jsonPath("$.code").value("INVALID_REQUEST"));
        mockMvc.perform(delete("/api/v1/assistant/conversations/bad.id").with(jwt()))
            .andExpect(status().isBadRequest());
        verifyNoInteractions(assistantService);
    }

    @Test
    void 깨진_JSON과_검증_실패는_400이고_서비스를_부르지_않는다() throws Exception {
        mockMvc.perform(post("/api/v1/assistant/messages").with(jwt())
                .contentType(MediaType.APPLICATION_JSON).content("{broken"))
            .andExpect(status().isBadRequest())
            .andExpect(jsonPath("$.code").value("INVALID_REQUEST"));
        mockMvc.perform(post("/api/v1/assistant/messages").with(jwt())
                .contentType(MediaType.APPLICATION_JSON).content(BODY.replace(REQUEST_ID, "x")))
            .andExpect(status().isBadRequest());
        mockMvc.perform(post("/api/v1/assistant/messages").with(jwt())
                .contentType(MediaType.APPLICATION_JSON).content(BODY.replace("\"text\",\"text\"", "\"voice\",\"text\"")))
            .andExpect(status().isBadRequest());
        verifyNoInteractions(assistantService);
    }

    @Test
    void 본문이_16KB를_넘으면_413이다() throws Exception {
        String big = BODY.replace("오사카역 근처 카페 찾아줘", "가".repeat(6000));

        mockMvc.perform(post("/api/v1/assistant/messages").with(jwt())
                .contentType(MediaType.APPLICATION_JSON).content(big))
            .andExpect(status().isPayloadTooLarge())
            .andExpect(jsonPath("$.code").value("PAYLOAD_TOO_LARGE"));
        verifyNoInteractions(assistantService);
    }

    @Test
    void 한도를_넘으면_429와_Retry_After다() throws Exception {
        when(assistantService.handleMessage(anyString(), anyString(), any(), anyString()))
            .thenThrow(new TooManyRequestsException(42));

        mockMvc.perform(post("/api/v1/assistant/messages").with(jwt())
                .contentType(MediaType.APPLICATION_JSON).content(BODY))
            .andExpect(status().isTooManyRequests())
            .andExpect(header().string("Retry-After", "42"));
    }

    @Test
    void 없는_대화는_404이고_꺼져_있으면_503이다() throws Exception {
        when(assistantService.handleMessage(anyString(), anyString(), any(), anyString()))
            .thenThrow(new BusinessException(ErrorCode.ASSISTANT_CONVERSATION_NOT_FOUND))
            .thenThrow(new BusinessException(ErrorCode.ASSISTANT_UNAVAILABLE));

        mockMvc.perform(post("/api/v1/assistant/messages").with(jwt())
                .contentType(MediaType.APPLICATION_JSON).content(BODY))
            .andExpect(status().isNotFound())
            .andExpect(jsonPath("$.code").value("ASSISTANT_CONVERSATION_NOT_FOUND"));
        mockMvc.perform(post("/api/v1/assistant/messages").with(jwt())
                .contentType(MediaType.APPLICATION_JSON).content(BODY))
            .andExpect(status().isServiceUnavailable())
            .andExpect(jsonPath("$.code").value("ASSISTANT_UNAVAILABLE"));
    }
}
