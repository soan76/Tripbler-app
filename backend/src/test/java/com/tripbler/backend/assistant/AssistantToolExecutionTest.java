package com.tripbler.backend.assistant;

import static com.tripbler.backend.assistant.AssistantConversationScenarioTest.cafes;
import static com.tripbler.backend.assistant.AssistantConversationScenarioTest.place;
import static com.tripbler.backend.assistant.AssistantConversationScenarioTest.shownPlaces;
import static com.tripbler.backend.assistant.AssistantFixture.context;
import static com.tripbler.backend.assistant.AssistantFixture.location;
import static com.tripbler.backend.assistant.AssistantFixture.text;
import static com.tripbler.backend.assistant.FakeLanguageModel.intent;
import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.EnumSource;

import com.tripbler.backend.assistant.llm.AssistantLanguageModel;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.PlacesProviderException;
import com.tripbler.backend.common.exception.TooManyRequestsException;
import com.tripbler.backend.common.exception.TranslationProviderException;
import com.tripbler.backend.crypto.dto.CryptoPriceResponse;
import com.tripbler.backend.place.dto.OpeningHoursResponse;
import com.tripbler.backend.place.dto.OpeningHoursResponse.LocalTimePoint;
import com.tripbler.backend.place.dto.PlaceResponse;
import com.tripbler.backend.translation.dto.TranslationModel;
import com.tripbler.backend.translation.dto.TranslationRequest;
import com.tripbler.backend.translation.dto.TranslationResponse;

// 도구 실행 구조(설계 3-5)와 영업시간(9-2), 안전성(9-4)의 가짜 LLM 자동화 테스트.
class AssistantToolExecutionTest {

    private final AssistantFixture fixture = new AssistantFixture();

    @AfterEach
    void close() {
        fixture.close();
    }

    // ---- 영업시간: 백엔드가 계산한 값을 그대로 전달하고, 상세 조회는 한 번이다 ----

    @ParameterizedTest
    @EnumSource(OpeningHoursResponse.Status.class)
    void 영업시간은_상세_조회_한_번의_값을_그대로_답한다(OpeningHoursResponse.Status status) {
        OpeningHoursResponse hours = new OpeningHoursResponse(status, "Asia/Tokyo",
            status == OpeningHoursResponse.Status.OPEN ? new LocalTimePoint("2026-12-18", "02:00", 1) : null,
            status == OpeningHoursResponse.Status.ON_BREAK ? new LocalTimePoint("2026-12-17", "17:00", 0) : null,
            null, 600L);
        PlaceResponse detail = new PlaceResponse("p1", "라멘집", 34.7, 135.5, "주소", null, "ramen", null, hours);
        when(fixture.places.getPlaceDetails(AssistantFixture.USER, "p1")).thenReturn(detail);
        fixture.model.reply(intent("place.detail", "{\"place\":{\"type\":\"selected\"},\"detailField\":\"hours\"}"));

        var answer = fixture.send(text(null, "거기 몇 시까지 해?", context(List.of("p1"), null)));

        assertThat(answer.status()).isEqualTo("completed");
        assertThat(answer.message().templateId()).isEqualTo("place.hours");
        assertThat(answer.message().values()).containsEntry("openingHours", hours).containsEntry("name", "라멘집");
        // 지도 상세 카드도 같은 값을 받는다.
        assertThat(((PlaceResponse) answer.actions().get(0).data().get("place")).openingHours()).isSameAs(hours);
        verify(fixture.places, times(1)).getPlaceDetails(AssistantFixture.USER, "p1");
        // 영업시간 답은 해석 외에 LLM을 더 부르지 않는다(LLM은 시각을 계산하지 않음).
        assertThat(fixture.model.calls()).isEqualTo(1);
    }

    @Test
    void 영업시간_정보가_없어도_조회가_성공하면_completed다() {
        when(fixture.places.getPlaceDetails(AssistantFixture.USER, "p1"))
            .thenReturn(new PlaceResponse("p1", "가게", 1.0, 1.0, null, null, null, null, null));
        fixture.model.reply(intent("place.detail", "{\"detailField\":\"hours\"}"));

        var answer = fixture.send(text(null, "거기 몇 시까지 해?", context(List.of("p1"), null)));

        assertThat(answer.status()).isEqualTo("completed");
        assertThat(answer.message().values()).containsEntry("openingHours", null);
    }

    @Test
    void 장소가_없으면_PLACE_NOT_FOUND로_실패한다() {
        when(fixture.places.getPlaceDetails(AssistantFixture.USER, "gone"))
            .thenThrow(new BusinessException(ErrorCode.RESOURCE_NOT_FOUND));
        fixture.model.reply(intent("place.detail", "{}"));

        var answer = fixture.send(text(null, "거기 주소", context(List.of(), "gone")));

        assertThat(answer.status()).isEqualTo("failed");
        assertThat(answer.errorCode()).isEqualTo("PLACE_NOT_FOUND");
        assertThat(answer.message().templateId()).isEqualTo("error.PLACE_NOT_FOUND");
        assertThat(answer.actions()).isEmpty();
    }

    // ---- 실패·빈 결과는 서로 다른 응답 ----

    @Test
    void 빈_결과는_성공과_다른_템플릿이다() {
        when(fixture.places.searchText(anyString(), anyString(), any(), any())).thenReturn(List.of());
        fixture.model.reply(intent("place.search", "{\"placeType\":\"카페\",\"region\":\"우메다\"}"));

        var answer = fixture.send(text(null, "우메다 카페"));

        assertThat(answer.status()).isEqualTo("completed");
        assertThat(answer.message().templateId()).isEqualTo("place.empty");
        assertThat(answer.actions()).isEmpty();
    }

    @Test
    void 장소_한도_초과는_TOOL_LIMIT_REACHED와_다시_시도_시간이다() {
        when(fixture.places.searchText(anyString(), anyString(), any(), any())).thenThrow(new TooManyRequestsException(30));
        fixture.model.reply(intent("place.search", "{\"placeType\":\"카페\",\"region\":\"우메다\"}"));

        var answer = fixture.send(text(null, "우메다 카페"));

        assertThat(answer.status()).isEqualTo("failed");
        assertThat(answer.errorCode()).isEqualTo("TOOL_LIMIT_REACHED");
        assertThat(answer.retryAfterSeconds()).isEqualTo(30L);
    }

    @Test
    void 제공자_장애는_기존_오류_코드_이름으로_실패한다() {
        when(fixture.places.searchText(anyString(), anyString(), any(), any()))
            .thenThrow(new PlacesProviderException(new RuntimeException()));
        when(fixture.translation.translate(anyString(), anyString(), any())).thenThrow(new TranslationProviderException());
        fixture.model.reply(intent("place.search", "{\"placeType\":\"카페\",\"region\":\"우메다\"}"),
            intent("translate.text", "{\"text\":\"화장실 어디예요\",\"targetLanguage\":{\"text\":\"일본어\"}}"));

        var searched = fixture.send(text(null, "우메다 카페"));
        assertThat(searched.status()).isEqualTo("failed");
        assertThat(searched.errorCode()).isEqualTo("PLACES_PROVIDER_UNAVAILABLE");
        String conversationId = searched.conversationId();
        var translated = fixture.send(text(conversationId, "화장실 어디예요를 일본어로"));
        assertThat(translated.errorCode()).isEqualTo("TRANSLATION_PROVIDER_UNAVAILABLE");
    }

    @Test
    void 해석_모델_실패는_ASSISTANT_MODEL_UNAVAILABLE이다() {
        fixture.model.reply(FakeLanguageModel.FAIL);

        var answer = fixture.send(text(null, "안녕"));

        assertThat(answer.status()).isEqualTo("failed");
        assertThat(answer.errorCode()).isEqualTo("ASSISTANT_MODEL_UNAVAILABLE");
    }

    // ---- 검증을 통과하지 못한 값으로 도구를 부르지 않는다 ----

    @Test
    void 허용_목록_밖_의도와_깨진_출력은_도구를_부르지_않고_이해하지_못함이다() {
        fixture.model.reply("{\"intents\":[{\"intent\":\"schedule.deleteAll\",\"confidence\":\"high\"}]}",
            "not json at all");

        var answer = fixture.send(text(null, "모든 일정 지워"));

        assertThat(answer.errorCode()).isEqualTo("ASSISTANT_NOT_UNDERSTOOD");
        assertThat(fixture.model.calls()).isEqualTo(2);
        verifyNoInteractions(fixture.places, fixture.exchange, fixture.crypto, fixture.translation);
    }

    @Test
    void 범위_밖_금액은_도구를_부르지_않고_금액을_되묻는다() {
        fixture.model.reply(intent("exchange.convert",
            "{\"amount\":{\"text\":\"-5엔\",\"value\":\"-5\"},\"fromCurrency\":{\"text\":\"엔\"}}"));

        var asked = fixture.send(text(null, "-5엔 얼마야"));

        assertThat(asked.pending().question().templateId()).isEqualTo("ask.amount");
        verifyNoInteractions(fixture.exchange);
    }

    @Test
    void 같은_통화끼리는_조회하지_않고_바꿀_통화를_묻는다() {
        fixture.model.reply(intent("exchange.convert",
            "{\"amount\":{\"text\":\"1만 원\"},\"fromCurrency\":{\"text\":\"원\"},\"toCurrency\":{\"text\":\"원\"}}"));

        var asked = fixture.send(text(null, "1만 원을 원으로"));

        assertThat(asked.pending().question().templateId()).isEqualTo("ask.currency");
        verifyNoInteractions(fixture.exchange);
    }

    @Test
    void 검색어가_100자를_넘으면_장소_서비스를_부르지_않는다() {
        String longType = "카".repeat(120);
        fixture.model.reply(intent("place.search", "{\"placeType\":\"" + longType + "\",\"region\":\"오사카\"}"));

        var asked = fixture.send(text(null, "긴 검색"));

        assertThat(asked.status()).isEqualTo("needs_input");
        verifyNoInteractions(fixture.places);
    }

    @Test
    void 주변_검색은_좌표를_넣은_텍스트_검색이고_반경_밖_결과를_뺀다() {
        List<PlaceResponse> results = List.of(
            place("near", "가까운 카페", 34.7005, 135.5),   // 약 55m
            place("far", "먼 카페", 34.7200, 135.5),        // 약 2.2km
            new PlaceResponse("nocoord", "좌표 없음", null, null, null, null, null, null, null));
        when(fixture.places.searchText(AssistantFixture.USER, "카페", 34.7, 135.5)).thenReturn(results);
        fixture.model.reply(intent("place.nearby", "{\"placeType\":\"카페\",\"walkingMinutes\":10}"));

        var asked = fixture.send(text(null, "걸어서 10분 안 카페"));
        var shown = fixture.send(location(asked.conversationId(), asked.pending().pendingId(), 34.7, 135.5));

        assertThat(shownPlaces(shown)).extracting(PlaceResponse::id).containsExactly("near");
        assertThat(shown.actions().get(0).data()).containsEntry("radiusMeters", 800).containsEntry("walkingMinutes", 10);
        assertThat(shown.actions().get(0).messages().succeeded().values()).containsEntry("walkingMinutes", 10);
        verify(fixture.places, never()).searchNearby(any(Double.class), any(Double.class), anyString(), any(Integer.class));
    }

    @Test
    void 반경_안에_결과가_없으면_빈_결과다() {
        when(fixture.places.searchText(AssistantFixture.USER, "카페", 34.7, 135.5)).thenReturn(cafes());
        fixture.model.reply(intent("place.nearby", "{\"placeType\":\"카페\",\"radiusMeters\":10}"));

        var asked = fixture.send(text(null, "10m 안 카페"));
        var shown = fixture.send(location(asked.conversationId(), asked.pending().pendingId(), 34.7, 135.5));

        assertThat(shown.message().templateId()).isEqualTo("place.empty");
    }

    // ---- 시세·번역·화면 열기·미지원 ----

    @Test
    void 시세는_KRW로만_답하고_다른_통화와_모르는_코인은_지원하지_않는다() {
        when(fixture.crypto.getCurrentPrice("BTC", "KRW")).thenReturn(
            new CryptoPriceResponse("BTC", "KRW", new BigDecimal("150000000"), Instant.parse("2026-12-17T00:59:00Z"), true));
        fixture.model.reply(intent("crypto.price", "{\"coin\":{\"text\":\"비트코인\"}}"),
            intent("crypto.price", "{\"coin\":{\"text\":\"비트코인\"},\"cryptoCurrency\":{\"text\":\"달러\"}}"),
            intent("crypto.price", "{\"coin\":{\"text\":\"없는코인\",\"value\":\"NOPE\"}}"));

        var price = fixture.send(text(null, "비트코인 지금 얼마?"));
        assertThat(price.message().templateId()).isEqualTo("crypto.price");
        assertThat(price.message().values()).containsEntry("stale", true).containsEntry("currency", "KRW");

        var usd = fixture.send(text(price.conversationId(), "비트코인 달러로"));
        assertThat(usd.status()).isEqualTo("unsupported");
        assertThat(usd.message().templateId()).isEqualTo("unsupported.cryptoCurrency");

        var unknown = fixture.send(text(price.conversationId(), "없는코인 얼마"));
        assertThat(unknown.message().templateId()).isEqualTo("unsupported.coin");
        verify(fixture.crypto, times(1)).getCurrentPrice(anyString(), anyString());
    }

    @Test
    void 번역은_자동_모델로_부르고_번역문을_그대로_답한다() {
        when(fixture.translation.translate(eq(AssistantFixture.USER), eq("127.0.0.1"),
            eq(new TranslationRequest("화장실 어디예요", "auto", "ja", "auto"))))
            .thenReturn(new TranslationResponse("ko", "ja", "トイレはどこですか", new TranslationModel("g", "Gemini", "gemini")));
        fixture.model.reply(intent("translate.text", "{\"text\":\"화장실 어디예요\",\"targetLanguage\":{\"text\":\"일본어\"}}"));

        var answer = fixture.send(text(null, "\"화장실 어디예요\"를 일본어로"));

        assertThat(answer.message().templateId()).isEqualTo("translation.result");
        assertThat(answer.message().values()).containsEntry("translatedText", "トイレはどこですか")
            .containsEntry("usedModelName", "Gemini");
        assertThat(fixture.model.calls()).isEqualTo(1);
    }

    @Test
    void 번역할_문장이_없으면_묻는다() {
        fixture.model.reply(intent("translate.text", "{\"targetLanguage\":{\"text\":\"영어\"}}"));

        var asked = fixture.send(text(null, "이거 영어로 뭐야?"));

        assertThat(asked.pending().question().templateId()).isEqualTo("ask.translationText");
        verifyNoInteractions(fixture.translation);
    }

    @Test
    void 화면_열기는_허용된_이름으로만_지시를_만든다() {
        fixture.model.reply(intent("app.open", "{\"screen\":\"photo_translation\"}"),
            intent("app.open", "{\"screen\":\"admin_panel\"}"));

        var open = fixture.send(text(null, "메뉴판 사진 번역하고 싶어"));
        assertThat(open.status()).isEqualTo("needs_app_action");
        assertThat(open.actions().get(0).type()).isEqualTo("screen.open");
        assertThat(open.actions().get(0).data()).containsEntry("screen", "photo_translation");
        assertThat(open.actions().get(0).expiresInSeconds()).isEqualTo(60);

        var asked = fixture.send(text(open.conversationId(), "관리자 화면 열어"));
        assertThat(asked.status()).isEqualTo("needs_input");
        assertThat(asked.actions()).isEmpty();
    }

    @Test
    void 일정_요청은_아직_지원하지_않고_수락하면_일정_탭을_연다() {
        fixture.model.reply("{\"intents\":[],\"unsupported\":{\"kind\":\"notYet\",\"text\":\"일정 추가\",\"screen\":\"schedule\"}}",
            "{\"intents\":[],\"pendingReply\":\"accept\"}");

        var answer = fixture.send(text(null, "내일 오후 3시에 오사카성 일정 추가"));
        assertThat(answer.status()).isEqualTo("unsupported");
        assertThat(answer.message().templateId()).isEqualTo("unsupported.notYet");
        assertThat(answer.pending().question().templateId()).isEqualTo("ask.openScreen");

        var opened = fixture.send(text(answer.conversationId(), "응"));
        assertThat(opened.actions().get(0).type()).isEqualTo("tab.open");
        assertThat(opened.actions().get(0).data()).containsEntry("tab", "schedule");
    }

    @Test
    void 거절하면_대기_작업만_지운다() {
        fixture.model.reply("{\"intents\":[],\"unsupported\":{\"kind\":\"outOfScope\",\"text\":\"호텔 예약\",\"screen\":\"map\"}}",
            "{\"intents\":[],\"pendingReply\":\"decline\"}");

        var answer = fixture.send(text(null, "오사카 호텔 예약해줘"));
        var declined = fixture.send(text(answer.conversationId(), "됐어"));

        assertThat(declined.status()).isEqualTo("completed");
        assertThat(declined.message().templateId()).isEqualTo("pending.declined");
    }

    // ---- 개인정보: LLM에 좌표·장소 ID·장소 이름·도구 결과를 보내지 않는다 ----

    @Test
    void LLM에_좌표와_장소_정보를_보내지_않는다() {
        when(fixture.places.searchText(AssistantFixture.USER, "카페", 34.7123, 135.4987)).thenReturn(cafes());
        when(fixture.places.getPlaceDetails(AssistantFixture.USER, "p1")).thenReturn(place("p1", "카페 A", 34.7, 135.5));
        fixture.model.reply(intent("place.nearby", "{\"placeType\":\"카페\"}"),
            intent("place.detail", "{\"place\":{\"type\":\"ordinal\",\"index\":1}}"),
            intent("greeting", "{}"));

        var asked = fixture.send(text(null, "근처 카페"));
        fixture.send(location(asked.conversationId(), asked.pending().pendingId(), 34.7123, 135.4987));
        fixture.send(text(asked.conversationId(), "첫 번째 거 알려줘", context(List.of("p1", "p2"), null)));
        fixture.send(text(asked.conversationId(), "고마워"));

        for (AssistantLanguageModel.LlmRequest request : fixture.model.requests()) {
            String everything = request.systemPrompt() + request.userMessage()
                + request.history().stream().map(AssistantLanguageModel.Turn::text).reduce("", String::concat);
            assertThat(everything).doesNotContain("34.7123", "135.4987", "p1", "p2", "카페 A", "주소 카페");
        }
    }

    @Test
    void 대화_기록은_8턴까지만_LLM에_보낸다() {
        for (int i = 0; i < 10; i++) {
            fixture.model.reply(intent("greeting", "{}"));
        }
        String conversationId = fixture.send(text(null, "안녕 0")).conversationId();
        for (int i = 1; i < 10; i++) {
            fixture.send(text(conversationId, "안녕 " + i));
        }

        var last = fixture.model.requests().get(9);
        assertThat(last.history()).hasSize(16);
        assertThat(last.history().get(0).text()).isEqualTo("안녕 1");
    }
}
