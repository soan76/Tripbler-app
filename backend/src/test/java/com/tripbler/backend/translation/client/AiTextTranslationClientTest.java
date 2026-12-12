package com.tripbler.backend.translation.client;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.header;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.jsonPath;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.requestTo;
import static org.springframework.test.web.client.response.MockRestResponseCreators.withServerError;
import static org.springframework.test.web.client.response.MockRestResponseCreators.withSuccess;

import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.test.web.client.MockRestServiceServer;
import org.springframework.web.client.RestClient;

import com.tripbler.backend.common.exception.TranslationProviderException;
import com.tripbler.backend.translation.dto.TranslationModel;

class AiTextTranslationClientTest {

    private final RestClient.Builder builder = RestClient.builder();
    private final MockRestServiceServer server = MockRestServiceServer.bindTo(builder).build();
    private final RestClient restClient = builder.build();

    private GeminiTextTranslationClient gemini(String key) {
        return new GeminiTextTranslationClient(restClient, key, new TranslationModel("g-1", "G", "gemini"));
    }

    private GptTextTranslationClient gpt() {
        return new GptTextTranslationClient(restClient, "key", new TranslationModel("o-1", "O", "gpt"));
    }

    @Test
    void Gemini는_고른_모델을_부르고_줄바꿈을_남긴다() {
        server.expect(requestTo("https://generativelanguage.googleapis.com/v1beta/models/g-1:generateContent"))
            .andExpect(header("x-goog-api-key", "key"))
            .andExpect(jsonPath("$.contents[0].parts[0].text").value("hello\nworld"))
            .andExpect(jsonPath("$.generationConfig.maxOutputTokens").value(4118))
            .andRespond(withSuccess("""
                {"candidates": [{"finishReason": "STOP", "content": {"parts": [
                  {"text": "생각", "thought": true}, {"text": "안녕\\n세상\\u202E "}]}}]}
                """, MediaType.APPLICATION_JSON));

        assertThat(gemini("key").translate("hello\nworld", "auto", "ko")).isEqualTo("안녕\n세상");
        server.verify();
    }

    @Test
    void GPT는_고른_모델을_부른다() {
        server.expect(requestTo("https://api.openai.com/v1/responses"))
            .andExpect(header("Authorization", "Bearer key"))
            .andExpect(jsonPath("$.model").value("o-1"))
            .andExpect(jsonPath("$.store").value(false))
            .andExpect(jsonPath("$.input").value("hello"))
            .andExpect(jsonPath("$.max_output_tokens").value(4106))
            .andRespond(withSuccess("""
                {"status": "completed", "output": [{"type": "reasoning"},
                  {"content": [{"type": "output_text", "text": "안녕"}]}]}
                """, MediaType.APPLICATION_JSON));

        assertThat(gpt().translate("hello", "en", "ko")).isEqualTo("안녕");
        server.verify();
    }

    @Test
    void 끝나지_않았거나_비었거나_너무_긴_응답은_장애로_본다() {
        String done = "{\"candidates\": [{\"finishReason\": \"%s\", \"content\": {\"parts\": [{\"text\": \"%s\"}]}}]}";

        for (String body : new String[] {
            "{}",
            "not json",
            done.formatted("MAX_TOKENS", "안녕"),
            done.formatted("STOP", " "),
            done.formatted("STOP", "가".repeat(201))
        }) {
            server.reset();
            server.expect(request -> { }).andRespond(withSuccess(body, MediaType.APPLICATION_JSON));
            assertThatThrownBy(() -> gemini("key").translate("hello", "en", "ko"))
                .isInstanceOf(TranslationProviderException.class).hasNoCause();
        }
    }

    @Test
    void 출력_상한은_글이_길어도_16000을_넘지_않는다() {
        assertThat(AiTextTranslationClient.maxOutputTokens("a".repeat(5000))).isEqualTo(14096);
        assertThat(AiTextTranslationClient.maxOutputTokens("a".repeat(9000))).isEqualTo(16000);
    }

    @Test
    void 서버_오류는_장애로_본다() {
        server.expect(request -> { }).andRespond(withServerError());

        assertThatThrownBy(() -> gpt().translate("hello", "en", "ko"))
            .isInstanceOf(TranslationProviderException.class).hasNoCause();
    }

    @Test
    void 키가_없으면_쓸_수_없고_외부로_부르지_않는다() {
        assertThat(gemini("").available()).isFalse();
        assertThatThrownBy(() -> gemini("").translate("hello", "en", "ko"))
            .isInstanceOf(TranslationProviderException.class);

    }
}
