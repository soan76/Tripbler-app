package com.tripbler.backend.translation.client;

import java.net.URI;
import java.net.http.HttpClient;
import java.time.Duration;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.MediaType;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.web.client.RestClient;

import com.tripbler.backend.common.exception.TranslationProviderException;
import com.tripbler.backend.translation.dto.TranslationModel;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * HTTP로 부르는 글 번역 모델(Gemini, GPT)의 공통 부분.
 *
 * <p>로그에는 제공자와 예외 클래스 이름만 남긴다(예외 메시지에 요청·응답 글자가 담길 수 있음).
 */
abstract class HttpAiTextTranslationClient implements AiTextTranslationClient {

    static final Duration READ_TIMEOUT = Duration.ofSeconds(30);

    private static final Logger log = LoggerFactory.getLogger(HttpAiTextTranslationClient.class);

    private final JsonMapper json = new JsonMapper();
    private final RestClient restClient;
    private final String apiKey;
    private final TranslationModel model;

    HttpAiTextTranslationClient(RestClient restClient, String apiKey, TranslationModel model) {
        this.restClient = restClient;
        this.apiKey = apiKey;
        this.model = model;
    }

    static RestClient createRestClient(Duration readTimeout) {
        var factory = new JdkClientHttpRequestFactory(
            HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build());
        factory.setReadTimeout(readTimeout);

        return RestClient.builder().requestFactory(factory).build();
    }

    abstract String url();

    abstract Map<String, String> authHeader(String apiKey);

    abstract Map<String, Object> payload(String systemPrompt, String text);

    /** 응답에서 번역 글자를 꺼낸다. 끝까지 만들지 못한 응답이면 빈 문자열. */
    abstract String outputText(JsonNode response);

    @Override
    public TranslationModel model() {
        return model;
    }

    @Override
    public boolean available() {
        return !apiKey.isBlank();
    }

    @Override
    public String translate(String text, String sourceLanguageCode, String targetLanguageCode) {
        if (!available()) {
            throw new TranslationProviderException();
        }

        String output;

        try {
            byte[] response = restClient.post()
                .uri(URI.create(url()))
                .headers(headers -> authHeader(apiKey).forEach(headers::set))
                .contentType(MediaType.APPLICATION_JSON)
                .body(json.writeValueAsBytes(payload(
                    AiTextTranslationClient.systemPrompt(sourceLanguageCode, targetLanguageCode), text)))
                .retrieve()
                .body(byte[].class);
            output = outputText(json.readTree(response));
        } catch (RuntimeException exception) {
            log.warn("AI 글 번역 실패: provider={} error={}", model.provider(), exception.getClass().getSimpleName());
            throw new TranslationProviderException();
        }

        return AiTextTranslationClient.checkedOutput(output, text);
    }
}
