package com.tripbler.backend.assistant;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.mock;

import org.junit.jupiter.api.Test;
import org.springframework.context.annotation.AnnotationConfigApplicationContext;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.ComponentScan;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.support.PropertySourcesPlaceholderConfigurer;
import org.springframework.validation.beanvalidation.LocalValidatorFactoryBean;

import com.tripbler.backend.assistant.llm.AssistantLanguageModel;
import com.tripbler.backend.assistant.service.AssistantService;
import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.crypto.service.CryptoService;
import com.tripbler.backend.exchange.service.ExchangeService;
import com.tripbler.backend.place.service.PlaceService;
import com.tripbler.backend.translation.service.TranslationService;

import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;

// 전체 애플리케이션 테스트는 DB가 있어야 떠서, assistant 패키지의 빈 조립만 DB 없이 확인한다.
// 키가 없으면 모델은 쓸 수 없다고 답해야 한다(503의 근거). 실제 Gemini는 부르지 않는다.
class AssistantWiringTest {

    @Configuration
    @ComponentScan("com.tripbler.backend.assistant")
    static class Slice {
        @Bean
        static PropertySourcesPlaceholderConfigurer placeholders() {
            return new PropertySourcesPlaceholderConfigurer();
        }

        @Bean
        AuthRateLimiter authRateLimiter() {
            return new AuthRateLimiter();
        }

        @Bean
        PlaceService placeService() {
            return mock(PlaceService.class);
        }

        @Bean
        ExchangeService exchangeService() {
            return mock(ExchangeService.class);
        }

        @Bean
        CryptoService cryptoService() {
            return mock(CryptoService.class);
        }

        @Bean
        TranslationService translationService() {
            return mock(TranslationService.class);
        }

        @Bean
        ObjectMapper objectMapper() {
            return JsonMapper.builder().build();
        }

        @Bean
        LocalValidatorFactoryBean validator() {
            return new LocalValidatorFactoryBean();
        }
    }

    @Test
    void 빈이_조립되고_키가_없으면_모델을_쓸_수_없다() {
        try (var context = new AnnotationConfigApplicationContext(Slice.class)) {
            assertThat(context.getBean(AssistantService.class)).isNotNull();
            AssistantLanguageModel model = context.getBean(AssistantLanguageModel.class);
            assertThat(model.modelId()).isEqualTo("gemini-3.1-flash-lite");
            // 테스트 환경에 GEMINI_API_KEY가 있으면 이 확인은 건너뛴다(값을 읽거나 출력하지 않음).
            if (System.getenv("GEMINI_API_KEY") == null) {
                assertThat(model.available()).isFalse();
            }
        }
    }
}
