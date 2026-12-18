package com.tripbler.backend.assistant;

import static com.tripbler.backend.assistant.AssistantFixture.choice;
import static com.tripbler.backend.assistant.AssistantFixture.context;
import static com.tripbler.backend.assistant.AssistantFixture.location;
import static com.tripbler.backend.assistant.AssistantFixture.text;
import static com.tripbler.backend.assistant.FakeLanguageModel.intent;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.math.BigDecimal;
import java.time.Duration;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import com.tripbler.backend.assistant.dto.AssistantMessageRequest.ActionResult;
import com.tripbler.backend.assistant.dto.AssistantMessageRequest.ActionStatus;
import com.tripbler.backend.assistant.dto.AssistantMessageRequest.Context;
import com.tripbler.backend.assistant.dto.AssistantMessageResponse;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.exchange.dto.ExchangeRateResponse;
import com.tripbler.backend.place.dto.PlaceResponse;

// 단기 기억 연속 대화 시나리오 10개(설계 3-4)와 1단계 세 흐름(로드맵 3-6). 가짜 LLM과 대역 Service만 쓴다.
class AssistantConversationScenarioTest {

    private final AssistantFixture fixture = new AssistantFixture();

    @AfterEach
    void close() {
        fixture.close();
    }

    static PlaceResponse place(String id, String name, double lat, double lng) {
        return new PlaceResponse(id, name, lat, lng, "주소 " + name, 4.5, "cafe", true, null);
    }

    static List<PlaceResponse> cafes() {
        return List.of(place("p1", "카페 A", 34.7025, 135.4959), place("p2", "카페 B", 34.7030, 135.4960),
            place("p3", "카페 C", 34.7040, 135.4970));
    }

    static ExchangeRateResponse rate(String base, String target, String value) {
        return new ExchangeRateResponse(base, Map.of(target, new BigDecimal(value)), LocalDate.of(2026, 12, 16),
            LocalDateTime.of(2026, 12, 16, 10, 20), false, ExchangeRateResponse.SOURCE_FRANKFURTER);
    }

    @SuppressWarnings("unchecked")
    static List<PlaceResponse> shownPlaces(AssistantMessageResponse response) {
        return (List<PlaceResponse>) response.actions().get(0).data().get("places");
    }

    // 흐름 1 + 시나리오 1: 근처 카페 → 위치 → 지도 표시 → "두 번째 거 몇 시까지 해?" → "거기 주소도"
    @Test
    void 근처_카페를_찾고_두_번째_장소의_영업시간과_주소를_답한다() {
        when(fixture.places.searchText(eq(AssistantFixture.USER), eq("카페"), eq(34.70), eq(135.50))).thenReturn(cafes());
        when(fixture.places.getPlaceDetails(AssistantFixture.USER, "p2")).thenReturn(place("p2", "카페 B", 34.7, 135.5));
        fixture.model.reply(
            intent("place.nearby", "{\"placeType\":\"카페\"}"),
            intent("place.detail", "{\"place\":{\"type\":\"ordinal\",\"index\":2},\"detailField\":\"hours\"}"),
            intent("place.detail", "{\"place\":{\"type\":\"selected\"},\"detailField\":\"address\"}"));

        var asked = fixture.send(text(null, "근처 카페 찾아줘"));
        assertThat(asked.status()).isEqualTo("needs_input");
        assertThat(asked.pending().kind()).isEqualTo("location");
        String conversationId = asked.conversationId();

        var shown = fixture.send(location(conversationId, asked.pending().pendingId(), 34.70, 135.50));
        assertThat(shown.status()).isEqualTo("needs_app_action");
        assertThat(shown.actions().get(0).type()).isEqualTo("map.showPlaces");
        assertThat(shown.actions().get(0).messages().succeeded().templateId()).isEqualTo("place.found");
        assertThat(shownPlaces(shown)).extracting(PlaceResponse::id).containsExactly("p1", "p2", "p3");

        // 앱 화면은 거리순으로 다시 정렬되어 p3, p2, p1 순서로 보인다: 순번은 화면 기준이다.
        Context screen = context(List.of("p3", "p2", "p1"), null);
        var hours = fixture.send(text(conversationId, "두 번째 거 몇 시까지 해?", screen));
        assertThat(hours.status()).isEqualTo("completed");
        assertThat(hours.message().templateId()).isEqualTo("place.hours");
        assertThat(hours.actions()).extracting(AssistantMessageResponse.Action::type).containsExactly("map.showPlaceDetail");

        var address = fixture.send(text(conversationId, "거기 주소도", context(List.of("p3", "p2", "p1"), null)));
        assertThat(address.message().templateId()).isEqualTo("place.detail");
        assertThat(address.message().values()).containsEntry("address", "주소 카페 B");

        verify(fixture.places, times(2)).getPlaceDetails(AssistantFixture.USER, "p2");
        verify(fixture.places, never()).searchNearby(any(Double.class), any(Double.class), anyString(), any(Integer.class));
    }

    // 흐름 3 + 시나리오 2: "카페 찾아줘" → 지역 질문 → "오사카역" → "아니 난바로"
    @Test
    void 지역을_되묻고_답으로_검색한_뒤_지역만_바꿔_다시_검색한다() {
        when(fixture.places.searchText(eq(AssistantFixture.USER), anyString(), isNull(), isNull())).thenReturn(cafes());
        fixture.model.reply(
            intent("place.search", "{\"placeType\":\"카페\"}"),
            "{\"intents\":[{\"intent\":\"place.search\",\"confidence\":\"high\",\"slots\":{\"region\":\"오사카역\"}}],"
                + "\"pendingReply\":\"answer\"}",
            intent("place.search", "{\"region\":\"난바\",\"usePrevious\":true}"));

        var asked = fixture.send(text(null, "카페 찾아줘"));
        assertThat(asked.status()).isEqualTo("needs_input");
        assertThat(asked.pending().kind()).isEqualTo("clarification");
        assertThat(asked.pending().question().templateId()).isEqualTo("ask.region");

        var first = fixture.send(text(asked.conversationId(), "오사카역"));
        assertThat(first.status()).isEqualTo("needs_app_action");
        verify(fixture.places).searchText(AssistantFixture.USER, "오사카역 카페", null, null);

        var second = fixture.send(text(asked.conversationId(), "아니 난바로"));
        assertThat(second.status()).isEqualTo("needs_app_action");
        verify(fixture.places).searchText(AssistantFixture.USER, "난바 카페", null, null);
        assertThat(second.actions().get(0).data().get("resultSetId"))
            .isNotEqualTo(first.actions().get(0).data().get("resultSetId"));
    }

    // 시나리오 3: "3만 엔 얼마야?" → "그럼 5만 엔은?" → "유로로는?" (환율은 매번 다시 조회)
    @Test
    void 금액과_통화만_바꿔_다시_계산한다() {
        when(fixture.exchange.getRates("JPY", "KRW")).thenReturn(rate("JPY", "KRW", "9.12"));
        when(fixture.exchange.getRates("JPY", "EUR")).thenReturn(rate("JPY", "EUR", "0.0061"));
        fixture.model.reply(
            intent("exchange.convert", "{\"amount\":{\"text\":\"3만 엔\",\"value\":\"30000\"},\"fromCurrency\":{\"text\":\"엔\"}}"),
            intent("exchange.convert", "{\"amount\":{\"text\":\"5만 엔\"},\"usePrevious\":true}"),
            intent("exchange.convert", "{\"toCurrency\":{\"text\":\"유로\"},\"usePrevious\":true}"));

        var first = fixture.send(text(null, "3만 엔 얼마야?"));
        assertThat(first.actions().get(0).type()).isEqualTo("exchange.calculate");
        assertThat(first.actions().get(0).data())
            .containsEntry("fromCurrency", "JPY").containsEntry("toCurrency", "KRW")
            .containsEntry("rate", new BigDecimal("9.12")).containsEntry("stale", false);
        assertThat((BigDecimal) first.actions().get(0).data().get("amount")).isEqualByComparingTo("30000");

        var second = fixture.send(text(first.conversationId(), "그럼 5만 엔은?"));
        assertThat((BigDecimal) second.actions().get(0).data().get("amount")).isEqualByComparingTo("50000");

        var third = fixture.send(text(first.conversationId(), "유로로는?"));
        assertThat(third.actions().get(0).data()).containsEntry("toCurrency", "EUR");
        assertThat((BigDecimal) third.actions().get(0).data().get("amount")).isEqualByComparingTo("50000");

        verify(fixture.exchange, times(2)).getRates("JPY", "KRW");
        verify(fixture.exchange, times(1)).getRates("JPY", "EUR");
    }

    // 시나리오 4: 복합 요청은 첫 의도만 실행하고 "응"으로 다음 의도를 실행한다.
    @Test
    void 복합_요청은_이어서_할지_묻고_수락하면_실행한다() {
        when(fixture.places.searchText(eq(AssistantFixture.USER), eq("카페"), eq(34.7), eq(135.5))).thenReturn(cafes());
        when(fixture.exchange.getRates("JPY", "KRW")).thenReturn(rate("JPY", "KRW", "9.12"));
        fixture.model.reply(
            "{\"intents\":[{\"intent\":\"place.nearby\",\"confidence\":\"high\",\"slots\":{\"placeType\":\"카페\"}},"
                + "{\"intent\":\"exchange.convert\",\"confidence\":\"high\",\"slots\":{\"amount\":{\"text\":\"3만 엔\"},"
                + "\"fromCurrency\":{\"text\":\"엔\"}}}]}",
            "{\"intents\":[],\"pendingReply\":\"accept\"}");

        var asked = fixture.send(text(null, "근처 카페 찾고 3만 엔 얼마인지도"));
        assertThat(asked.pending().kind()).isEqualTo("location");
        verify(fixture.exchange, never()).getRates(anyString(), anyString());

        var shown = fixture.send(location(asked.conversationId(), asked.pending().pendingId(), 34.7, 135.5));
        assertThat(shown.status()).isEqualTo("needs_app_action");
        assertThat(shown.pending().kind()).isEqualTo("continue");
        assertThat(shown.pending().question().templateId()).isEqualTo("ask.continue");
        assertThat(shown.pending().question().values()).containsEntry("intent", "exchange.convert");

        var converted = fixture.send(text(asked.conversationId(), "응"));
        assertThat(converted.actions().get(0).type()).isEqualTo("exchange.calculate");
        verify(fixture.exchange, times(1)).getRates("JPY", "KRW");
    }

    // 시나리오 5: 검색 중 취소 → 취소한 결과는 나타나지 않고, 화면 목록이 없으면 순번은 되묻는다.
    @Test
    void 취소한_검색_결과는_기억에_남지_않는다() throws Exception {
        CountDownLatch searching = new CountDownLatch(1);
        CountDownLatch release = new CountDownLatch(1);
        when(fixture.places.searchText(eq(AssistantFixture.USER), anyString(), isNull(), isNull())).thenAnswer(call -> {
            searching.countDown();
            release.await(5, TimeUnit.SECONDS);
            return cafes();
        });
        fixture.model.reply(intent("greeting", "{}"),
            intent("place.search", "{\"placeType\":\"라멘집\",\"region\":\"난바\"}"),
            intent("place.detail", "{\"place\":{\"type\":\"ordinal\",\"index\":2}}"));
        String conversationId = fixture.send(text(null, "안녕")).conversationId();

        var request = text(conversationId, "난바 라멘집 찾아줘");
        var pending = java.util.concurrent.CompletableFuture.supplyAsync(() -> fixture.send(request));
        assertThat(searching.await(5, TimeUnit.SECONDS)).isTrue();
        fixture.service.cancel(AssistantFixture.USER, request.requestId());
        var cancelled = pending.get(5, TimeUnit.SECONDS);
        release.countDown();

        assertThat(cancelled.status()).isEqualTo("cancelled");
        assertThat(cancelled.errorCode()).isEqualTo("USER_CANCELLED");
        assertThat(cancelled.actions()).isEmpty();

        Thread.sleep(100); // 늦게 끝난 검색이 기억에 쓰지 않는지 본다.
        var asked = fixture.send(text(conversationId, "두 번째 거"));
        assertThat(asked.status()).isEqualTo("needs_input");
        assertThat(asked.pending().question().templateId()).isEqualTo("ask.reference");
        verify(fixture.places, never()).getPlaceDetails(anyString(), anyString());
    }

    // 시나리오 6: 지도에서 직접 고른 장소
    @Test
    void 지도에서_고른_장소의_영업시간을_답한다() {
        when(fixture.places.getPlaceDetails(AssistantFixture.USER, "picked")).thenReturn(place("picked", "선택한 곳", 1, 1));
        fixture.model.reply(intent("place.detail", "{\"place\":{\"type\":\"selected\"},\"detailField\":\"hours\"}"));

        var answer = fixture.send(text(null, "거기 몇 시까지 해?", context(List.of(), "picked")));

        assertThat(answer.message().templateId()).isEqualTo("place.hours");
        assertThat(answer.message().values()).containsEntry("name", "선택한 곳");
        verify(fixture.places, times(1)).getPlaceDetails(AssistantFixture.USER, "picked");
    }

    // 시나리오 7: 결과 3곳에서 "다섯 번째 거"
    @Test
    void 범위_밖_순번은_추측하지_않고_되묻는다() {
        fixture.model.reply(intent("place.detail", "{\"place\":{\"type\":\"ordinal\",\"index\":5}}"));

        var asked = fixture.send(text(null, "다섯 번째 거 몇 시까지 해?", context(List.of("p1", "p2", "p3"), null)));

        assertThat(asked.status()).isEqualTo("needs_input");
        assertThat(asked.pending().question().templateId()).isEqualTo("ask.reference");
        verify(fixture.places, never()).getPlaceDetails(anyString(), anyString());
    }

    // 시나리오 8: 여행 나라가 호주면 "달러"는 호주 달러
    @Test
    void 여행_나라로_겹치는_통화를_정한다() {
        when(fixture.exchange.getRates("AUD", "KRW")).thenReturn(rate("AUD", "KRW", "905.1"));
        fixture.model.reply(intent("exchange.convert", "{\"amount\":{\"text\":\"50달러\"},\"fromCurrency\":{\"text\":\"달러\"}}"));

        var converted = fixture.send(text(null, "50달러 얼마야?", new Context("KRW", List.of("AU"), null)));

        assertThat(converted.actions().get(0).data()).containsEntry("fromCurrency", "AUD");
    }

    // 시나리오 9: 다른 사용자는 대화를 볼 수 없다(없는 대화와 같은 404).
    @Test
    void 다른_사용자의_대화_ID로는_상태를_읽을_수_없다() {
        fixture.model.reply(intent("greeting", "{}"));
        String conversationId = fixture.send(text(null, "안녕")).conversationId();

        assertThatThrownBy(() -> fixture.send("user-2", text(conversationId, "아까 그 카페")))
            .isInstanceOfSatisfying(BusinessException.class,
                error -> assertThat(error.getErrorCode()).isEqualTo(ErrorCode.ASSISTANT_CONVERSATION_NOT_FOUND));
        assertThat(fixture.model.calls()).isEqualTo(1);
    }

    // 시나리오 10: 30분 넘게 쉬면 대화가 사라진다.
    @Test
    void 쉬는_시간이_지나면_대화를_찾을_수_없다() {
        fixture.model.reply(intent("greeting", "{}"), intent("greeting", "{}"));
        String conversationId = fixture.send(text(null, "안녕")).conversationId();

        fixture.clock.advance(Duration.ofMinutes(40));

        assertThatThrownBy(() -> fixture.send(text(conversationId, "아까 거 두 번째")))
            .isInstanceOfSatisfying(BusinessException.class,
                error -> assertThat(error.getErrorCode()).isEqualTo(ErrorCode.ASSISTANT_CONVERSATION_NOT_FOUND));
        // 앱은 새 requestId로 conversationId 없이 다시 보낸다.
        assertThat(fixture.send(text(null, "아까 거 두 번째")).status()).isEqualTo("completed");
    }

    // 흐름 2: 일반 질문은 도구 없이 답한다(해석 1회 + 답변 1회).
    @Test
    void 일반_질문은_LLM_답변으로_답한다() {
        fixture.model.reply(intent("general.question", "{}"), "오사카는 보통 3~4박으로 많이 다녀와요.");

        var answer = fixture.send(text(null, "오사카 여행은 몇 박이 좋아?"));

        assertThat(answer.status()).isEqualTo("completed");
        assertThat(answer.message().templateId()).isEqualTo("answer.text");
        assertThat(answer.message().values()).containsEntry("text", "오사카는 보통 3~4박으로 많이 다녀와요.");
        assertThat(fixture.model.calls()).isEqualTo(2);
    }

    @Test
    void 통화_후보를_선택지로_묻고_고른_통화로_계산한다() {
        when(fixture.exchange.getRates("AUD", "KRW")).thenReturn(rate("AUD", "KRW", "905.1"));
        fixture.model.reply(intent("exchange.convert", "{\"amount\":{\"text\":\"100달러\"},\"fromCurrency\":{\"text\":\"달러\"}}"));

        var asked = fixture.send(text(null, "100달러 얼마야?"));
        assertThat(asked.pending().kind()).isEqualTo("choice");
        var aud = asked.pending().choices().stream()
            .filter(item -> "AUD".equals(item.label().values().get("currency")))
            .findFirst().orElseThrow();

        var converted = fixture.send(choice(asked.conversationId(), asked.pending().pendingId(), aud.choiceId()));

        assertThat(converted.actions().get(0).data()).containsEntry("fromCurrency", "AUD");
        // 같은 질문 ID로 다시 고르면 끝난 질문이다(한 번만 실행).
        var again = fixture.send(choice(asked.conversationId(), asked.pending().pendingId(), aud.choiceId()));
        assertThat(again.status()).isEqualTo("failed");
        assertThat(again.errorCode()).isEqualTo("ASSISTANT_PENDING_ENDED");
        verify(fixture.exchange, times(1)).getRates("AUD", "KRW");
        // 선택지 답은 LLM을 부르지 않는다.
        assertThat(fixture.model.calls()).isEqualTo(1);
    }

    // 실측(2026-12-17): 가벼운 모델이 의도만 맞히고 slots를 통째로 빼서 "어떤 곳을 찾을까요?"를 되풀이했다.
    static final String NEARBY_NO_SLOTS = "{\"intents\":[{\"intent\":\"place.nearby\",\"confidence\":\"high\"}]}";

    static String answerWithoutSlots(String intent) {
        return "{\"pendingReply\":\"answer\",\"intents\":[{\"intent\":\"" + intent + "\",\"confidence\":\"high\"}]}";
    }

    @Test
    void 모델이_slots를_빼도_장소_종류_답을_그대로_써서_다시_묻지_않는다() {
        when(fixture.places.searchText(eq(AssistantFixture.USER), eq("카페"), eq(34.70), eq(135.50))).thenReturn(cafes());
        fixture.model.reply(NEARBY_NO_SLOTS, answerWithoutSlots("place.nearby"));

        var asked = fixture.send(text(null, "근처 카페 찾아줘"));
        assertThat(asked.pending().question().templateId()).isEqualTo("ask.placeType");

        var location = fixture.send(text(asked.conversationId(), " 카페 "));
        assertThat(location.status()).isEqualTo("needs_input");
        assertThat(location.pending().kind()).isEqualTo("location");

        var shown = fixture.send(location(asked.conversationId(), location.pending().pendingId(), 34.70, 135.50));
        assertThat(shown.actions().get(0).type()).isEqualTo("map.showPlaces");
    }

    @Test
    void 모델이_slots를_빼도_지역_답을_그대로_써서_검색한다() {
        when(fixture.places.searchText(eq(AssistantFixture.USER), anyString(), isNull(), isNull())).thenReturn(cafes());
        fixture.model.reply(intent("place.search", "{\"placeType\":\"카페\"}"), answerWithoutSlots("place.search"));

        var asked = fixture.send(text(null, "카페 찾아줘"));
        assertThat(asked.pending().question().templateId()).isEqualTo("ask.region");

        var shown = fixture.send(text(asked.conversationId(), "오사카역"));
        assertThat(shown.status()).isEqualTo("needs_app_action");
        verify(fixture.places).searchText(AssistantFixture.USER, "오사카역 카페", null, null);
    }

    @Test
    void 위치_대신_지역을_답했는데_slots가_없으면_그_문장을_지역으로_쓴다() {
        when(fixture.places.searchText(eq(AssistantFixture.USER), anyString(), isNull(), isNull())).thenReturn(cafes());
        fixture.model.reply(intent("place.nearby", "{\"placeType\":\"카페\"}"), answerWithoutSlots("place.nearby"));

        var asked = fixture.send(text(null, "근처 카페 찾아줘"));
        assertThat(asked.pending().kind()).isEqualTo("location");

        var shown = fixture.send(text(asked.conversationId(), "난바"));
        assertThat(shown.status()).isEqualTo("needs_app_action");
        verify(fixture.places).searchText(AssistantFixture.USER, "난바 카페", null, null);
    }

    @Test
    void 긴_문장이나_다른_의도의_답은_칸에_넣지_않고_다시_묻는다() {
        fixture.model.reply(intent("place.search", "{\"placeType\":\"카페\"}"),
            answerWithoutSlots("place.search"), answerWithoutSlots("exchange.rate"));

        var asked = fixture.send(text(null, "카페 찾아줘"));
        var longAnswer = fixture.send(text(asked.conversationId(), "음 글쎄요 어디가 좋을지 잘 모르겠는데 추천해 주실 수 있나요"));
        assertThat(longAnswer.pending().question().templateId()).isEqualTo("ask.region");

        var otherIntent = fixture.send(text(asked.conversationId(), "오사카역"));
        assertThat(otherIntent.status()).isEqualTo("completed");
        assertThat(otherIntent.message().templateId()).isEqualTo("ask.gaveUp");
        verify(fixture.places, never()).searchText(anyString(), anyString(), any(), any());
    }

    @Test
    void 같은_항목을_두_번_물어도_채워지지_않으면_그만_묻는다() {
        // 의도 없이 답이라고만 하면 무엇을 채울지 알 수 없어 사용자 문장을 쓰지 않는다.
        String noRegion = "{\"intents\":[],\"pendingReply\":\"answer\"}";
        fixture.model.reply(intent("place.search", "{\"placeType\":\"카페\"}"), noRegion, noRegion);

        var first = fixture.send(text(null, "카페 찾아줘"));
        var second = fixture.send(text(first.conversationId(), "음..."));
        assertThat(second.pending().question().templateId()).isEqualTo("ask.region");
        var third = fixture.send(text(first.conversationId(), "글쎄"));

        assertThat(third.status()).isEqualTo("completed");
        assertThat(third.message().templateId()).isEqualTo("ask.gaveUp");
        verify(fixture.places, never()).searchText(anyString(), anyString(), any(), any());
    }

    @Test
    void 표시하지_못한_목록은_아까_그것으로_참조하지_않는다() {
        when(fixture.places.searchText(eq(AssistantFixture.USER), anyString(), isNull(), isNull())).thenReturn(cafes());
        fixture.model.reply(intent("place.search", "{\"placeType\":\"카페\",\"region\":\"우메다\"}"),
            intent("place.detail", "{\"place\":{\"type\":\"earlier\",\"hint\":\"카페 A\"}}"));

        var shown = fixture.send(text(null, "우메다 카페 찾아줘"));
        String actionId = shown.actions().get(0).actionId();

        var asked = fixture.send(text(shown.conversationId(), "아까 그 카페 A", context(),
            List.of(new ActionResult(actionId, ActionStatus.failed, "MAP_UNAVAILABLE"))));

        assertThat(asked.pending().question().templateId()).isEqualTo("ask.reference");
        verify(fixture.places, never()).getPlaceDetails(anyString(), anyString());
    }
}
