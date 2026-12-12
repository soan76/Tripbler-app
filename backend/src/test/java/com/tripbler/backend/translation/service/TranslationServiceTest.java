package com.tripbler.backend.translation.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import java.util.List;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.exception.TranslationProviderException;
import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.translation.client.AiTextTranslationClient;
import com.tripbler.backend.translation.client.TranslationClient;
import com.tripbler.backend.translation.dto.TranslationModel;
import com.tripbler.backend.translation.dto.TranslationRequest;

class TranslationServiceTest {

    private final TranslationClient google = mock(TranslationClient.class);
    private final AiTextTranslationClient first = client("a-1", true);
    private final AiTextTranslationClient second = client("b-1", true);
    private final AiTextTranslationClient noKey = client("c-1", false);
    private final AuthRateLimiter limiter = mock(AuthRateLimiter.class);
    private final TranslationService service =
        new TranslationService(google, List.of(first, noKey, second), limiter);

    private static AiTextTranslationClient client(String id, boolean available) {
        AiTextTranslationClient client = mock(AiTextTranslationClient.class);
        when(client.model()).thenReturn(new TranslationModel(id, "이름 " + id, "gemini"));
        when(client.available()).thenReturn(available);
        when(client.translate(anyString(), anyString(), anyString())).thenReturn("AI " + id);
        return client;
    }

    @BeforeEach
    void setUp() {
        when(google.translate("hello", "en", "ko")).thenReturn("구글");
    }

    private static TranslationRequest request(String modelId) {
        return new TranslationRequest("hello", "en", "ko", modelId);
    }

    private void verifyGoogleNotCalled() {
        verify(google, never()).translate(anyString(), anyString(), anyString());
    }

    private static void assertCode(Runnable call, ErrorCode code) {
        assertThatThrownBy(call::run).isInstanceOfSatisfying(BusinessException.class,
            exception -> assertThat(exception.getErrorCode()).isEqualTo(code));
    }

    @Test
    void 목록에는_키가_있는_모델만_순서대로_나온다() {
        assertThat(service.models().models()).extracting(TranslationModel::id).containsExactly("a-1", "b-1");
        assertThat(new TranslationService(google, List.of(noKey), limiter).models().models()).isEmpty();
    }

    @Test
    void 모델을_고르면_그_모델만_쓴다() {
        var response = service.translate("u", "ip", request("b-1"));

        assertThat(response.translatedText()).isEqualTo("AI b-1");
        assertThat(response.usedModel().id()).isEqualTo("b-1");
        verify(limiter).acquireKeys(anyList());
        verify(first, never()).translate(anyString(), anyString(), anyString());
        verifyGoogleNotCalled();
    }

    @Test
    void 고른_모델이_실패하면_다른_모델로_바꾸지_않는다() {
        when(first.translate(anyString(), anyString(), anyString())).thenThrow(new TranslationProviderException());

        assertCode(() -> service.translate("u", "ip", request("a-1")), ErrorCode.TRANSLATION_PROVIDER_UNAVAILABLE);
        verifyGoogleNotCalled();
    }

    @Test
    void 모르는_모델과_키가_없는_모델은_거절한다() {
        for (String id : List.of("unknown", "c-1", "google-translate")) {
            assertCode(() -> service.translate("u", "ip", request(id)), ErrorCode.TRANSLATION_MODEL_NOT_AVAILABLE);
        }
        // 번역할 필요가 없는 요청이어도 모델을 검사한다.
        assertCode(() -> service.translate("u", "ip", new TranslationRequest("hi", "ko", "ko", "unknown")),
            ErrorCode.TRANSLATION_MODEL_NOT_AVAILABLE);
        verifyNoInteractions(limiter);
        verifyGoogleNotCalled();
    }

    @Test
    void 로그인하지_않고_모델을_고르면_거절한다() {
        assertCode(() -> service.translate(null, "ip", request("a-1")), ErrorCode.UNAUTHORIZED);
    }

    @Test
    void 자동은_차례로_시도하고_실제_쓴_모델을_알린다() {
        assertThat(service.translate("u", "ip", request("auto")).usedModel().id()).isEqualTo("a-1");

        when(first.translate(anyString(), anyString(), anyString())).thenThrow(new TranslationProviderException());
        var next = service.translate("u", "ip", request("auto"));
        assertThat(next.usedModel().id()).isEqualTo("b-1");
        assertThat(next.translatedText()).isEqualTo("AI b-1");
        // 성공 1번 + 실패 뒤 다음 모델까지 2번: 유료 호출마다 센다.
        verify(limiter, times(3)).acquireKeys(anyList());

        when(second.translate(anyString(), anyString(), anyString())).thenThrow(new TranslationProviderException());
        var last = service.translate("u", "ip", request("auto"));
        assertThat(last.usedModel()).isEqualTo(TranslationService.GOOGLE);
        assertThat(last.translatedText()).isEqualTo("구글");
    }

    @Test
    void 자동은_로그인하지_않았거나_한도를_넘으면_Google을_쓴다() {
        assertThat(service.translate(null, "ip", request("auto")).usedModel()).isEqualTo(TranslationService.GOOGLE);

        doThrow(new TooManyRequestsException(5)).when(limiter).acquireKeys(anyList());
        assertThat(service.translate("u", "ip", request("auto")).usedModel()).isEqualTo(TranslationService.GOOGLE);
        verify(first, never()).translate(anyString(), anyString(), anyString());

        // 직접 고른 모델은 조용히 바꾸지 않고 한도 초과를 알린다.
        assertThatThrownBy(() -> service.translate("u", "ip", request("a-1")))
            .isInstanceOf(TooManyRequestsException.class);
    }

    @Test
    void 모델이_없는_이전_앱_요청은_Google을_쓴다() {
        assertThat(service.translate("u", "ip", request(null)).usedModel()).isEqualTo(TranslationService.GOOGLE);
        verifyNoInteractions(limiter);
    }

    @Test
    void 언어가_같으면_호출하지_않고_쓴_모델도_없다() {
        var response = service.translate("u", "ip", new TranslationRequest("hi", "ko", "KO", "a-1"));

        assertThat(response.translatedText()).isEqualTo("hi");
        assertThat(response.usedModel()).isNull();
        verifyNoInteractions(limiter);
        verifyGoogleNotCalled();
    }
}
