package com.tripbler.backend.assistant;

import static com.tripbler.backend.assistant.AssistantFixture.context;
import static com.tripbler.backend.assistant.AssistantFixture.text;
import static com.tripbler.backend.assistant.FakeLanguageModel.intent;
import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.util.List;
import java.util.regex.Pattern;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

import com.tripbler.backend.assistant.dto.AssistantMessageResponse.TemplateMessage;
import com.tripbler.backend.place.dto.PlaceResponse;
import com.tripbler.backend.translation.dto.TranslationModel;
import com.tripbler.backend.translation.dto.TranslationRequest;
import com.tripbler.backend.translation.dto.TranslationResponse;

// LLM 답변과 외부 서비스 결과(장소 이름, 번역문)에 섞인 양방향·보이지 않는 문자가 응답 템플릿 값에서 지워지는지 확인한다.
class AssistantDisplayTextTest {

    private static final Pattern HIDDEN = Pattern.compile("[\\p{Cf}\\p{Cc}&&[^\\n]]");

    private final AssistantFixture fixture = new AssistantFixture();

    @AfterEach
    void close() {
        fixture.close();
    }

    private static void assertNoHiddenCharacters(TemplateMessage message) {
        message.values().values().stream()
            .filter(String.class::isInstance)
            .forEach(value -> assertThat(HIDDEN.matcher((String) value).find()).as(value.toString()).isFalse());
    }

    @Test
    void LLM_답변의_양방향_문자를_지우고_줄바꿈은_남긴다() {
        fixture.model.reply(intent("general.question", "{}"), "\u202E오사카는\u200B 3~4박이\n좋아요.\u2066");

        var answer = fixture.send(text(null, "오사카 여행은 몇 박이 좋아?"));

        assertThat(answer.message().templateId()).isEqualTo("answer.text");
        assertThat(answer.message().values()).containsEntry("text", "오사카는 3~4박이\n좋아요.");
    }

    @Test
    void 장소_이름과_라벨의_양방향_문자를_지운다() {
        when(fixture.places.searchText(anyString(), anyString(), isNull(), isNull())).thenReturn(List.of(
            new PlaceResponse("p1", "\u202E카페 A\u202C", 34.70, 135.49, "주소\u200F A", 4.5, "cafe", true, null)));
        when(fixture.places.getPlaceDetails(AssistantFixture.USER, "p1")).thenReturn(
            new PlaceResponse("p1", "\u202E카페 A\u202C", 34.70, 135.49, "주소\u200F A", 4.5, "cafe", true, null));
        fixture.model.reply(
            intent("place.search", "{\"placeType\":\"카페\",\"region\":\"\u2067우메다\u2069\"}"),
            intent("place.detail", "{\"place\":{\"type\":\"ordinal\",\"index\":1}}"));

        var shown = fixture.send(text(null, "우메다 카페"));
        assertThat(shown.status()).isEqualTo("needs_app_action");
        assertNoHiddenCharacters(shown.actions().get(0).messages().succeeded());

        var detail = fixture.send(text(shown.conversationId(), "첫 번째 거 알려줘", context(List.of("p1"), null)));
        assertThat(detail.message().templateId()).isEqualTo("place.detail");
        assertThat(detail.message().values()).containsEntry("name", "카페 A").containsEntry("address", "주소 A");
    }

    @Test
    void 번역문의_양방향_문자를_지운다() {
        when(fixture.translation.translate(anyString(), anyString(), any()))
            .thenReturn(new TranslationResponse("ko", "ja", "\u202Eトイレは\u200Bどこですか", new TranslationModel("g", "Gemini", "gemini")));
        fixture.model.reply(intent("translate.text", "{\"text\":\"화장실 어디예요\",\"targetLanguage\":{\"text\":\"일본어\"}}"));

        var answer = fixture.send(text(null, "\"화장실 어디예요\"를 일본어로"));

        assertThat(answer.message().templateId()).isEqualTo("translation.result");
        assertThat(answer.message().values()).containsEntry("translatedText", "トイレはどこですか");
    }

    @Test
    void 이어서_번역할_때는_정리된_번역문을_원문으로_쓴다() {
        when(fixture.translation.translate(anyString(), anyString(), any()))
            .thenReturn(new TranslationResponse("ko", "ja", "\u202Eトイレは\u200Bどこですか", new TranslationModel("g", "Gemini", "gemini")))
            .thenReturn(new TranslationResponse("ja", "en", "Where is the restroom?", new TranslationModel("g", "Gemini", "gemini")));
        fixture.model.reply(intent("translate.text", "{\"text\":\"화장실 어디예요\",\"targetLanguage\":{\"text\":\"일본어\"}}"));
        var first = fixture.send(text(null, "\"화장실 어디예요\"를 일본어로"));

        fixture.model.reply(intent("translate.text", "{\"usePreviousAnswer\":true,\"targetLanguage\":{\"text\":\"영어\"}}"));
        fixture.send(text(first.conversationId(), "그걸 영어로"));

        ArgumentCaptor<TranslationRequest> request = ArgumentCaptor.forClass(TranslationRequest.class);
        verify(fixture.translation, times(2)).translate(anyString(), anyString(), request.capture());
        assertThat(request.getAllValues().get(1).text()).isEqualTo("トイレはどこですか");
    }

    @Test
    void 번역문은_LRM_RLM_ALM을_남기고_RLO는_지운다() {
        when(fixture.translation.translate(anyString(), anyString(), any()))
            .thenReturn(new TranslationResponse("ko", "ar", "\u202E\u0627\u0644\u0633\u0639\u0631\u200F 100\u200E$\u061C",
                new TranslationModel("g", "Gemini", "gemini")));
        fixture.model.reply(intent("translate.text", "{\"text\":\"가격은 100달러\",\"targetLanguage\":{\"text\":\"아랍어\"}}"));

        var answer = fixture.send(text(null, "\"가격은 100달러\"를 아랍어로"));

        assertThat(answer.message().templateId()).isEqualTo("translation.result");
        assertThat(answer.message().values())
            .containsEntry("translatedText", "\u0627\u0644\u0633\u0639\u0631\u200F 100\u200E$\u061C");
    }

    @Test
    void 번역문_밖의_값에서는_LRM도_지운다() {
        fixture.model.reply(intent("general.question", "{}"), "\u05E9\u05DC\u05D5\u05DD\u200E 5\u200F");
        var answer = fixture.send(text(null, "히브리어 인사 알려줘"));
        assertThat(answer.message().values()).containsEntry("text", "\u05E9\u05DC\u05D5\u05DD 5");

        when(fixture.places.searchText(anyString(), anyString(), isNull(), isNull())).thenReturn(List.of(
            new PlaceResponse("p1", "\u200E카페 A\u200F", 34.70, 135.49, "주소 A", 4.5, "cafe", true, null)));
        when(fixture.places.getPlaceDetails(AssistantFixture.USER, "p1")).thenReturn(
            new PlaceResponse("p1", "\u200E카페 A\u200F", 34.70, 135.49, "주소 A", 4.5, "cafe", true, null));
        fixture.model.reply(
            intent("place.search", "{\"placeType\":\"카페\",\"region\":\"우메다\"}"),
            intent("place.detail", "{\"place\":{\"type\":\"ordinal\",\"index\":1}}"));
        var shown = fixture.send(text(null, "우메다 카페"));
        var detail = fixture.send(text(shown.conversationId(), "첫 번째 거 알려줘", context(List.of("p1"), null)));
        assertThat(detail.message().values()).containsEntry("name", "카페 A");
    }

    @Test
    void 정리_뒤_빈_값은_null로_보낸다() {
        fixture.model.reply("{\"intents\":[],\"unsupported\":{\"kind\":\"realtime\",\"text\":\"\u202E\u200B\"}}");

        var answer = fixture.send(text(null, "날씨 알려줘"));

        assertThat(answer.status()).isEqualTo("unsupported");
        assertThat(answer.message().values()).containsEntry("text", null);
    }
}
