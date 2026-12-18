package com.tripbler.backend.assistant.llm;

import java.net.URI;
import java.net.http.HttpClient;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.MediaType;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/**
 * Gemini generateContent로 부르는 집사 LLM. 구조화된 출력은 responseJsonSchema로 요청하고 함수 호출 기능은 쓰지 않는다.
 *
 * <p>로그에는 모델 ID, 토큰 수, 예외 클래스 이름만 남긴다(요청·응답 글자를 남기지 않음).
 */
@Component
public class GeminiAssistantLanguageModel implements AssistantLanguageModel {

    // 요청 하나의 상한(20초) 안에서 해석과 답변을 부를 수 있게 짧게 둔다.
    static final Duration READ_TIMEOUT = Duration.ofSeconds(15);

    private static final Logger log = LoggerFactory.getLogger(GeminiAssistantLanguageModel.class);

    private final JsonMapper json = new JsonMapper();
    private final RestClient restClient;
    private final String apiKey;
    private final String model;

    @Autowired
    public GeminiAssistantLanguageModel(
        @Value("${GEMINI_API_KEY:}") String apiKey,
        @Value("${assistant.llm.gemini-model:gemini-3.1-flash-lite}") String model
    ) {
        this(createRestClient(), apiKey, model);
    }

    GeminiAssistantLanguageModel(RestClient restClient, String apiKey, String model) {
        this.restClient = restClient;
        this.apiKey = apiKey == null ? "" : apiKey;
        this.model = model;
    }

    private static RestClient createRestClient() {
        var factory = new JdkClientHttpRequestFactory(
            HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build());
        factory.setReadTimeout(READ_TIMEOUT);
        return RestClient.builder().requestFactory(factory).build();
    }

    @Override
    public boolean available() {
        return !apiKey.isBlank();
    }

    @Override
    public String modelId() {
        return model;
    }

    @Override
    public String complete(LlmRequest request) {
        if (!available()) {
            throw new AssistantModelException("no-key");
        }

        JsonNode response;
        try {
            byte[] body = restClient.post()
                .uri(URI.create("https://generativelanguage.googleapis.com/v1beta/models/" + model + ":generateContent"))
                .header("x-goog-api-key", apiKey)
                .contentType(MediaType.APPLICATION_JSON)
                .body(json.writeValueAsBytes(payload(request)))
                .retrieve()
                .body(byte[].class);
            response = json.readTree(body);
        } catch (RuntimeException exception) {
            log.warn("집사 LLM 호출 실패: model={} error={}", model, exception.getClass().getSimpleName());
            throw new AssistantModelException("call-failed");
        }

        JsonNode usage = response.path("usageMetadata");
        log.info("집사 LLM 호출: model={} promptTokens={} outputTokens={}",
            model, usage.path("promptTokenCount").asLong(0), usage.path("candidatesTokenCount").asLong(0));

        String text = candidateText(response);
        if (text.isEmpty()) {
            throw new AssistantModelException("incomplete");
        }
        return text;
    }

    Map<String, Object> payload(LlmRequest request) {
        List<Object> contents = new ArrayList<>();
        for (AssistantLanguageModel.Turn turn : request.history()) {
            contents.add(Map.of(
                "role", "assistant".equals(turn.role()) ? "model" : "user",
                "parts", List.of(Map.of("text", turn.text()))));
        }
        contents.add(Map.of("role", "user", "parts", List.of(Map.of("text", request.userMessage()))));

        Map<String, Object> generationConfig = new LinkedHashMap<>();
        generationConfig.put("maxOutputTokens", request.maxOutputTokens());
        if (request.jsonSchema() != null) {
            generationConfig.put("responseMimeType", "application/json");
            generationConfig.put("responseJsonSchema", request.jsonSchema());
        }

        return Map.of(
            "systemInstruction", Map.of("parts", List.of(Map.of("text", request.systemPrompt()))),
            "contents", contents,
            "generationConfig", generationConfig);
    }

    /** 응답의 글자(생각 제외). 끝까지 만들지 못한 응답이면 빈 문자열. */
    static String candidateText(JsonNode response) {
        JsonNode candidate = response.path("candidates").path(0);
        if (!"STOP".equals(candidate.path("finishReason").asText(""))) {
            return "";
        }

        StringBuilder text = new StringBuilder();
        for (JsonNode part : candidate.path("content").path("parts")) {
            if (!part.path("thought").asBoolean(false)) {
                text.append(part.path("text").asText(""));
            }
        }
        return text.toString().strip();
    }
}
