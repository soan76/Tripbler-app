package com.tripbler.backend.translation;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.mock;

import java.util.List;
import java.util.Map;
import java.util.function.Supplier;

import org.junit.jupiter.api.Test;
import org.springframework.context.annotation.AnnotationConfigApplicationContext;
import org.springframework.core.env.MapPropertySource;
import org.springframework.test.util.ReflectionTestUtils;

import com.tripbler.backend.common.ratelimit.AuthRateLimiter;
import com.tripbler.backend.exchange.service.ExchangeService;
import com.tripbler.backend.translation.client.GeminiLineTranslationClient;
import com.tripbler.backend.translation.client.GeminiTextTranslationClient;
import com.tripbler.backend.translation.client.GptTextTranslationClient;
import com.tripbler.backend.translation.client.GoogleLineTranslationClient;
import com.tripbler.backend.translation.client.GoogleTranslationClient;
import com.tripbler.backend.translation.client.LineTranslationClient;
import com.tripbler.backend.translation.service.KrwPriceConverter;
import com.tripbler.backend.translation.service.LineTranslationService;
import com.tripbler.backend.translation.service.PriceExtractor;
import com.tripbler.backend.translation.service.TranslationService;
import com.tripbler.backend.translation.dto.TranslationModel;

/**
 * DB 없이 줄별 번역 빈만 띄워, 생성자가 여러 개인 Gemini 클라이언트를 스프링이 공개 생성자로 만들고
 * 서비스에 연결하는지, 같은 인터페이스의 Google 대체 클라이언트와 함께 있어도 이름으로 구분해 주입되는지
 * 확인한다. 키가 없고 번역을 부르지 않으므로 외부 호출은 일어나지 않는다.
 */
class TranslationLinesWiringTest {

    @Test
    void 글_번역_모델은_Gemini_GPT_순서로_연결된다() {
        try (var context = new AnnotationConfigApplicationContext()) {
            context.getEnvironment().getPropertySources().addFirst(new MapPropertySource("test", Map.of(
                "GEMINI_API_KEY", "test", "OPENAI_API_KEY", "test",
                "translation.text.gemini.model", "g", "translation.text.gemini.name", "G",
                "translation.text.gpt.model", "o", "translation.text.gpt.name", "O")));
            context.registerBean(AuthRateLimiter.class, () -> mock(AuthRateLimiter.class));
            context.registerBean(GoogleTranslationClient.class, () -> mock(GoogleTranslationClient.class));
            context.register(
                GptTextTranslationClient.class,
                GeminiTextTranslationClient.class,
                TranslationService.class
            );
            context.refresh();

            assertEquals(List.of("g", "o"), context.getBean(TranslationService.class).models().models()
                .stream().map(TranslationModel::id).toList());
        }
    }

    @Test
    void 키가_없어도_빈이_만들어지고_서비스에_연결된다() {
        try (var context = new AnnotationConfigApplicationContext()) {
            Supplier<ExchangeService> exchange = () -> mock(ExchangeService.class);
            Supplier<AuthRateLimiter> limiter = () -> mock(AuthRateLimiter.class);
            context.registerBean(ExchangeService.class, exchange);
            context.registerBean(AuthRateLimiter.class, limiter);
            context.registerBean(GoogleTranslationClient.class, () -> mock(GoogleTranslationClient.class));
            context.register(
                GeminiLineTranslationClient.class,
                GoogleLineTranslationClient.class,
                PriceExtractor.class,
                KrwPriceConverter.class,
                LineTranslationService.class
            );
            context.refresh();

            assertEquals(2, context.getBeansOfType(LineTranslationClient.class).size());
            assertInstanceOf(GoogleLineTranslationClient.class, context.getBean("googleLineTranslationClient"));
            var service = context.getBean(LineTranslationService.class);
            assertSame(context.getBean(GeminiLineTranslationClient.class),
                ReflectionTestUtils.getField(service, "client"));
            assertSame(context.getBean(GoogleLineTranslationClient.class),
                ReflectionTestUtils.getField(service, "fallbackClient"));
        }
    }
}
