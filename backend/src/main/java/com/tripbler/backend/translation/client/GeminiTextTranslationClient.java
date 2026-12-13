package com.tripbler.backend.translation.client;

import java.util.List;
import java.util.Map;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

import com.tripbler.backend.translation.dto.TranslationModel;

import tools.jackson.databind.JsonNode;

@Component
@Order(1)
public class GeminiTextTranslationClient extends HttpAiTextTranslationClient {

    @Autowired
    public GeminiTextTranslationClient(
        @Value("${GEMINI_API_KEY:}") String apiKey,
        @Value("${translation.text.gemini.model}") String modelId,
        @Value("${translation.text.gemini.name}") String modelName
    ) {
        this(createRestClient(READ_TIMEOUT), apiKey, new TranslationModel(modelId, modelName, "gemini"));
    }

    GeminiTextTranslationClient(RestClient restClient, String apiKey, TranslationModel model) {
        super(restClient, apiKey, model);
    }

    @Override
    String url() {
        return "https://generativelanguage.googleapis.com/v1beta/models/" + model().id() + ":generateContent";
    }

    @Override
    Map<String, String> authHeader(String apiKey) {
        return Map.of("x-goog-api-key", apiKey);
    }

    @Override
    Map<String, Object> payload(String systemPrompt, String text) {
        return Map.of(
            "systemInstruction", Map.of("parts", List.of(Map.of("text", systemPrompt))),
            "contents", List.of(Map.of("role", "user", "parts", List.of(Map.of("text", text)))),
            "generationConfig", Map.of("maxOutputTokens", AiTextTranslationClient.maxOutputTokens(text))
        );
    }

    @Override
    String outputText(JsonNode response) {
        return candidateText(response);
    }

    /** 응답의 글자(생각 제외). 끝까지 만들지 못한 응답이면 빈 문자열. */
    static String candidateText(JsonNode response) {
        var candidate = response.path("candidates").path(0);

        if (!"STOP".equals(candidate.path("finishReason").asText(""))) {
            return "";
        }

        var text = new StringBuilder();

        for (var part : candidate.path("content").path("parts")) {
            if (!part.path("thought").asBoolean(false)) {
                text.append(part.path("text").asText(""));
            }
        }

        return text.toString();
    }
}
