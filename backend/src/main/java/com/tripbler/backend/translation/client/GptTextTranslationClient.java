package com.tripbler.backend.translation.client;

import java.util.Map;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

import com.tripbler.backend.translation.dto.TranslationModel;

import tools.jackson.databind.JsonNode;

@Component
@Order(2)
public class GptTextTranslationClient extends HttpAiTextTranslationClient {

    @Autowired
    public GptTextTranslationClient(
        @Value("${OPENAI_API_KEY:}") String apiKey,
        @Value("${translation.text.gpt.model}") String modelId,
        @Value("${translation.text.gpt.name}") String modelName
    ) {
        this(createRestClient(READ_TIMEOUT), apiKey, new TranslationModel(modelId, modelName, "gpt"));
    }

    GptTextTranslationClient(RestClient restClient, String apiKey, TranslationModel model) {
        super(restClient, apiKey, model);
    }

    @Override
    String url() {
        return "https://api.openai.com/v1/responses";
    }

    @Override
    Map<String, String> authHeader(String apiKey) {
        return Map.of("Authorization", "Bearer " + apiKey);
    }

    @Override
    Map<String, Object> payload(String systemPrompt, String text) {
        return Map.of("model", model().id(), "instructions", systemPrompt, "input", text, "store", false,
            "max_output_tokens", AiTextTranslationClient.maxOutputTokens(text));
    }

    @Override
    String outputText(JsonNode response) {
        if (!"completed".equals(response.path("status").asText(""))) {
            return "";
        }

        var text = new StringBuilder();

        for (var item : response.path("output")) {
            for (var part : item.path("content")) {
                if ("output_text".equals(part.path("type").asText(""))) {
                    text.append(part.path("text").asText(""));
                }
            }
        }

        return text.toString();
    }
}
