package com.tripbler.backend.translation.controller;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.argThat;
import static org.mockito.BDDMockito.given;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.List;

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
import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.exception.TranslationProviderException;
import com.tripbler.backend.common.security.CustomAccessDeniedHandler;
import com.tripbler.backend.common.security.CustomAuthenticationEntryPoint;
import com.tripbler.backend.translation.dto.TranslationModel;
import com.tripbler.backend.translation.dto.TranslationModelsResponse;
import com.tripbler.backend.translation.dto.TranslationResponse;
import com.tripbler.backend.translation.service.LineTranslationService;
import com.tripbler.backend.translation.service.PhotoTranslationService;
import com.tripbler.backend.translation.service.TranslationService;

@WebMvcTest(TranslationController.class)
@Import({
    GlobalExceptionHandler.class,
    SecurityConfig.class,
    CustomAuthenticationEntryPoint.class,
    CustomAccessDeniedHandler.class
})
class TranslationControllerTest {

    @Autowired
    private MockMvc mockMvc;

    @MockitoBean
    private JwtDecoder jwtDecoder;

    @MockitoBean
    private TranslationService translationService;

    // 같은 컨트롤러의 줄별 번역이 쓰는 서비스. 이 테스트에서는 부르지 않는다.
    @MockitoBean
    private LineTranslationService lineTranslationService;

    // 같은 컨트롤러의 사진 번역이 쓰는 서비스. 이 테스트에서는 부르지 않는다.
    @MockitoBean
    private PhotoTranslationService photoTranslationService;

    @Test
    void 정상_번역요청은_200을_반환한다()
        throws Exception {

        given(
            translationService.translate(any(), any(), any())
        ).willReturn(
            new TranslationResponse(
                "en",
                "ko",
                "안녕하세요",
                new TranslationModel("m-1", "Model 1", "gemini")
            )
        );

        mockMvc.perform(
                post("/api/v1/translation")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content("""
                        {
                          "text": "Hello",
                          "sourceLanguageCode": "en",
                          "targetLanguageCode": "ko"
                        }
                        """)
            )
            .andExpect(status().isOk())
            .andExpect(
                content().contentTypeCompatibleWith(
                    MediaType.APPLICATION_JSON
                )
            )
            .andExpect(
                jsonPath("$.sourceLanguageCode")
                    .value("en")
            )
            .andExpect(
                jsonPath("$.targetLanguageCode")
                    .value("ko")
            )
            .andExpect(
                jsonPath("$.translatedText")
                    .value("안녕하세요")
            )
            .andExpect(jsonPath("$.usedModel.id").value("m-1"))
            .andExpect(jsonPath("$.usedModel.name").value("Model 1"))
            .andExpect(jsonPath("$.usedModel.provider").value("gemini"));
    }

    @Test
    void 고른_모델을_서비스에_넘기고_쓸_수_없으면_400을_반환한다() throws Exception {
        given(translationService.translate(any(), any(), argThat(request -> "m-9".equals(request.modelId()))))
            .willThrow(new BusinessException(ErrorCode.TRANSLATION_MODEL_NOT_AVAILABLE));

        mockMvc.perform(post("/api/v1/translation").contentType(MediaType.APPLICATION_JSON).content("""
                {"text": "Hello", "sourceLanguageCode": "en", "targetLanguageCode": "ko", "modelId": "m-9"}
                """))
            .andExpect(status().isBadRequest())
            .andExpect(jsonPath("$.code").value("TRANSLATION_MODEL_NOT_AVAILABLE"));
    }

    @Test
    void 로그인_없는_번역도_한도를_넘으면_429와_기다릴_시간을_반환한다() throws Exception {
        given(translationService.translate(any(), any(), any())).willThrow(new TooManyRequestsException(30));

        mockMvc.perform(post("/api/v1/translation").contentType(MediaType.APPLICATION_JSON).content("""
                {"text": "Hello", "sourceLanguageCode": "en", "targetLanguageCode": "ko", "modelId": "auto"}
                """))
            .andExpect(status().isTooManyRequests())
            .andExpect(header().string("Retry-After", "30"))
            .andExpect(jsonPath("$.code").value("TOO_MANY_REQUESTS"));
    }

    @Test
    void 모델_ID_형식이_틀리면_400을_반환한다() throws Exception {
        mockMvc.perform(post("/api/v1/translation").contentType(MediaType.APPLICATION_JSON).content("""
                {"text": "Hello", "sourceLanguageCode": "en", "targetLanguageCode": "ko", "modelId": "../x y"}
                """))
            .andExpect(status().isBadRequest())
            .andExpect(jsonPath("$.code").value("INVALID_REQUEST"));
    }

    @Test
    void 모델_목록을_반환하고_없으면_빈_목록이다() throws Exception {
        given(translationService.models()).willReturn(
            new TranslationModelsResponse(List.of(new TranslationModel("m-1", "Model 1", "gpt"))),
            new TranslationModelsResponse(List.of())
        );

        mockMvc.perform(get("/api/v1/translation/models"))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.models[0].id").value("m-1"))
            .andExpect(jsonPath("$.models[0].name").value("Model 1"))
            .andExpect(jsonPath("$.models[0].provider").value("gpt"));
        mockMvc.perform(get("/api/v1/translation/models"))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.models").isEmpty());
    }

    @Test
    void 번역할_텍스트가_비어있으면_400을_반환한다()
        throws Exception {

        mockMvc.perform(
                post("/api/v1/translation")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content("""
                        {
                          "text": "",
                          "sourceLanguageCode": "en",
                          "targetLanguageCode": "ko"
                        }
                        """)
            )
            .andExpect(status().isBadRequest())
            .andExpect(
                jsonPath("$.code")
                    .value("INVALID_REQUEST")
            );
    }

    @Test
    void 원본_언어코드가_잘못되면_400을_반환한다()
        throws Exception {

        mockMvc.perform(
                post("/api/v1/translation")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content("""
                        {
                          "text": "Hello",
                          "sourceLanguageCode": "english",
                          "targetLanguageCode": "ko"
                        }
                        """)
            )
            .andExpect(status().isBadRequest())
            .andExpect(
                jsonPath("$.code")
                    .value("INVALID_REQUEST")
            );
    }

    @Test
    void 대상_언어코드가_잘못되면_400을_반환한다()
        throws Exception {

        mockMvc.perform(
                post("/api/v1/translation")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content("""
                        {
                          "text": "Hello",
                          "sourceLanguageCode": "en",
                          "targetLanguageCode": "korean"
                        }
                        """)
            )
            .andExpect(status().isBadRequest())
            .andExpect(
                jsonPath("$.code")
                    .value("INVALID_REQUEST")
            );
    }

    @Test
    void 번역_제공서비스를_사용할수없으면_503을_반환한다()
        throws Exception {

        given(
            translationService.translate(any(), any(), any())
        ).willThrow(
            new TranslationProviderException()
        );

        mockMvc.perform(
                post("/api/v1/translation")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content("""
                        {
                          "text": "Hello",
                          "sourceLanguageCode": "en",
                          "targetLanguageCode": "ko"
                        }
                        """)
            )
            .andExpect(
                status().isServiceUnavailable()
            )
            .andExpect(
                jsonPath("$.code")
                    .value(
                        "TRANSLATION_PROVIDER_UNAVAILABLE"
                    )
            )
            .andExpect(
                jsonPath("$.message")
                    .value(
                        "현재 번역 서비스를 이용할 수 없습니다. 잠시 후 다시 시도해 주세요."
                    )
            )
            .andExpect(
                jsonPath("$.path")
                    .value("/api/v1/translation")
            );
    }

    @Test
    void 예상하지못한_오류가_발생하면_500을_반환한다()
        throws Exception {

        given(
            translationService.translate(any(), any(), any())
        ).willThrow(
            new RuntimeException(
                "예상하지 못한 오류"
            )
        );

        mockMvc.perform(
                post("/api/v1/translation")
                    .contentType(MediaType.APPLICATION_JSON)
                    .content("""
                        {
                          "text": "Hello",
                          "sourceLanguageCode": "en",
                          "targetLanguageCode": "ko"
                        }
                        """)
            )
            .andExpect(
                status().isInternalServerError()
            )
            .andExpect(
                jsonPath("$.code")
                    .value("INTERNAL_SERVER_ERROR")
            )
            .andExpect(
                jsonPath("$.message")
                    .value(
                        "서버 내부 오류가 발생했습니다."
                    )
            );
    }

    // 사진 번역 경로에만 400으로 바꾼 HttpMediaTypeNotSupportedException이 다른 경로에서는 기존처럼 500인지 확인한다.
    @Test
    void 사진번역이_아닌_경로의_지원하지않는_본문형식은_기존처럼_500을_반환한다()
        throws Exception {

        mockMvc.perform(
                post("/api/v1/translation")
                    .contentType(MediaType.TEXT_PLAIN)
                    .content("Hello")
            )
            .andExpect(
                status().isInternalServerError()
            )
            .andExpect(
                jsonPath("$.code")
                    .value("INTERNAL_SERVER_ERROR")
            );
    }
}
