package com.tripbler.backend.translation.service;

import java.time.Duration;
import java.util.List;

import org.springframework.stereotype.Service;

import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.exception.TranslationProviderException;
import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.common.ratelimit.RateLimitBucket;
import com.tripbler.backend.translation.client.AiTextTranslationClient;
import com.tripbler.backend.translation.client.TranslationClient;
import com.tripbler.backend.translation.dto.TranslationModel;
import com.tripbler.backend.translation.dto.TranslationModelsResponse;
import com.tripbler.backend.translation.dto.TranslationRequest;
import com.tripbler.backend.translation.dto.TranslationResponse;

/** 글 번역. 계약: docs/translation-text-api.md */
@Service
public class TranslationService {

    static final String AUTO_MODEL_ID = "auto";

    /** 자동 선택의 마지막 대체. 고를 수 있는 목록에는 넣지 않는다. */
    static final TranslationModel GOOGLE = new TranslationModel("google-translate", "Google 번역", "google");

    // 자동 선택에서 이 시간이 지나면 다음 AI 모델을 시도하지 않고 Google로 넘어간다.
    private static final Duration AUTO_AI_BUDGET = Duration.ofSeconds(30);

    private final TranslationClient googleClient;
    private final List<AiTextTranslationClient> aiClients;
    private final AuthRateLimiter rateLimiter;

    public TranslationService(
        TranslationClient googleClient,
        List<AiTextTranslationClient> aiClients,
        AuthRateLimiter rateLimiter
    ) {
        this.googleClient = googleClient;
        this.aiClients = List.copyOf(aiClients);
        this.rateLimiter = rateLimiter;
    }

    /** 지금 고를 수 있는 AI 모델. 외부 호출은 하지 않는다. */
    public TranslationModelsResponse models() {
        return new TranslationModelsResponse(
            availableClients().stream().map(AiTextTranslationClient::model).toList()
        );
    }

    /**
     * @param userId 로그인한 사용자. 로그인하지 않았으면 null이고 유료 AI 모델을 쓰지 않는다.
     * @param clientIp 접속 주소. IP별 한도(AI·Google)의 키.
     */
    public TranslationResponse translate(String userId, String clientIp, TranslationRequest request) {
        String text = request.text().trim();
        String source = request.sourceLanguageCode().toLowerCase();
        String target = request.targetLanguageCode().toLowerCase();
        String modelId = request.modelId();
        boolean auto = AUTO_MODEL_ID.equals(modelId);

        AiTextTranslationClient chosen = modelId == null || auto ? null : chosenClient(userId, modelId);

        // 원본과 대상 언어가 같으면 외부 API를 호출하지 않는다.
        if (source.equals(target)) {
            return new TranslationResponse(source, target, text, null);
        }

        if (chosen != null) {
            acquireAiLimits(userId, clientIp);

            return new TranslationResponse(source, target, chosen.translate(text, source, target), chosen.model());
        }

        if (auto) {
            TranslationResponse translated = translateWithFirstAvailable(userId, clientIp, text, source, target);

            if (translated != null) {
                return translated;
            }
        }

        acquireGoogleLimits(clientIp);

        return new TranslationResponse(source, target, googleClient.translate(text, source, target), GOOGLE);
    }

    private List<AiTextTranslationClient> availableClients() {
        return aiClients.stream().filter(AiTextTranslationClient::available).toList();
    }

    private AiTextTranslationClient chosenClient(String userId, String modelId) {
        if (userId == null) {
            throw new BusinessException(ErrorCode.UNAUTHORIZED);
        }

        return availableClients().stream()
            .filter(client -> client.model().id().equals(modelId))
            .findFirst()
            .orElseThrow(() -> new BusinessException(ErrorCode.TRANSLATION_MODEL_NOT_AVAILABLE));
    }

    /** 자동 선택: 쓸 수 있는 AI를 차례로 시도한다. 로그인·호출 한도·장애로 못 쓰면 null(Google로 대체). */
    private TranslationResponse translateWithFirstAvailable(
        String userId,
        String clientIp,
        String text,
        String source,
        String target
    ) {
        if (userId == null) {
            return null;
        }

        long startedAt = System.nanoTime();

        for (AiTextTranslationClient client : availableClients()) {
            if (System.nanoTime() - startedAt > AUTO_AI_BUDGET.toNanos()) {
                return null;
            }

            try {
                // 유료 호출 수를 세는 한도라 시도마다 센다.
                acquireAiLimits(userId, clientIp);

                return new TranslationResponse(source, target, client.translate(text, source, target), client.model());
            } catch (TooManyRequestsException exception) {
                return null;
            } catch (TranslationProviderException exception) {
                // 실패 이유는 각 클라이언트가 남겼다. 다음 모델을 시도한다.
            }
        }

        return null;
    }

    private void acquireAiLimits(String userId, String clientIp) {
        rateLimiter.acquireKeys(List.of(
            new AuthRateLimiter.Key(RateLimitBucket.TRANSLATION_TEXT_AI_USER_MINUTE, userId),
            new AuthRateLimiter.Key(RateLimitBucket.TRANSLATION_TEXT_AI_USER_DAY, userId),
            new AuthRateLimiter.Key(RateLimitBucket.TRANSLATION_TEXT_AI_IP_MINUTE, clientIp),
            new AuthRateLimiter.Key(RateLimitBucket.TRANSLATION_TEXT_AI_IP_DAY, clientIp),
            new AuthRateLimiter.Key(RateLimitBucket.TRANSLATION_TEXT_AI_GLOBAL_HOUR, "global"),
            new AuthRateLimiter.Key(RateLimitBucket.TRANSLATION_TEXT_AI_GLOBAL_DAY, "global")
        ));
    }

    /** 로그인 없이도 부를 수 있는 유료 호출이라 IP와 서버 전체로 센다. 넘으면 대체할 번역이 없어 429가 된다. */
    private void acquireGoogleLimits(String clientIp) {
        rateLimiter.acquireKeys(List.of(
            new AuthRateLimiter.Key(RateLimitBucket.TRANSLATION_TEXT_GOOGLE_IP_MINUTE, clientIp),
            new AuthRateLimiter.Key(RateLimitBucket.TRANSLATION_TEXT_GOOGLE_IP_DAY, clientIp),
            new AuthRateLimiter.Key(RateLimitBucket.TRANSLATION_TEXT_GOOGLE_GLOBAL_HOUR, "global"),
            new AuthRateLimiter.Key(RateLimitBucket.TRANSLATION_TEXT_GOOGLE_GLOBAL_DAY, "global")
        ));
    }
}
