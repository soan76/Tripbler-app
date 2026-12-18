package com.tripbler.backend.assistant.intent;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.springframework.stereotype.Component;

import com.tripbler.backend.assistant.dto.AssistantMessageResponse.TemplateMessage;
import com.tripbler.backend.assistant.engine.AppActions;
import com.tripbler.backend.assistant.engine.Questions;
import com.tripbler.backend.assistant.engine.ReferenceResolver;
import com.tripbler.backend.assistant.engine.Templates;
import com.tripbler.backend.assistant.engine.TurnContext;
import com.tripbler.backend.assistant.engine.TurnOutcome;
import com.tripbler.backend.assistant.interpret.Interpretation.Confidence;
import com.tripbler.backend.assistant.interpret.Interpretation.Intent;
import com.tripbler.backend.assistant.interpret.Interpretation.IntentCall;
import com.tripbler.backend.assistant.interpret.Interpretation.Slots;
import com.tripbler.backend.assistant.memory.ConversationMemory.LastAction;
import com.tripbler.backend.assistant.memory.ConversationMemory.PlaceItem;
import com.tripbler.backend.assistant.memory.ConversationMemory.ResultSet;
import com.tripbler.backend.assistant.memory.PendingAction.ChoiceKind;
import com.tripbler.backend.assistant.memory.ServerIds;
import com.tripbler.backend.assistant.normalize.RadiusNormalizer;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.place.dto.PlaceResponse;
import com.tripbler.backend.place.service.PlaceQueryNormalizer;
import com.tripbler.backend.place.service.PlaceService;

/**
 * 장소 검색·주변 장소·상세(영업시간 포함). 기존 PlaceService를 직접 부르며 사용자별 한도는 그대로 적용된다.
 *
 * <p>주변 검색도 좌표를 넣은 텍스트 검색으로 한다. searchNearby와 /nearby는 쓰지 않는다.
 * 반경을 말했으면 결과의 실제 직선거리로 반경 밖 결과를 뺀다. 상세 조회는 요청 하나에 한 번이다.
 */
@Component
public class PlaceIntentHandler {

    static final int MAX_PLACES = 20;

    private final PlaceService placeService;

    public PlaceIntentHandler(PlaceService placeService) {
        this.placeService = placeService;
    }

    /** 지역을 지정한 검색. 지역이 없으면 묻는다. */
    public TurnOutcome search(TurnContext ctx, IntentCall call) {
        Slots slots = call.slots();
        String what = what(slots);
        if (what == null) {
            return Questions.ask(ctx, call, "placeType", "ask.placeType", slots.region());
        }
        if (slots.region() == null) {
            return Questions.ask(ctx, call, "region", "ask.region", what);
        }
        String query = queryOrNull(slots.region() + " " + what);
        if (query == null) {
            return Questions.ask(ctx, call, "query", "ask.rephrase", null);
        }

        ctx.ensureActive();
        List<PlaceResponse> places;
        try {
            places = placeService.searchText(ctx.userId(), query, null, null);
        } catch (RuntimeException exception) {
            return ToolFailures.toOutcome(exception, ErrorCode.PLACES_PROVIDER_UNAVAILABLE);
        }
        return showPlaces(ctx, call, what, places, null);
    }

    /** 현재 위치 주변 검색. 종류가 있으면 기기 위치를 요청한다(앱이 위치로 답하거나 지역을 문장으로 답함). */
    public TurnOutcome nearby(TurnContext ctx, IntentCall call) {
        Slots slots = call.slots();
        String what = what(slots);
        if (what == null) {
            return Questions.ask(ctx, call, "placeType", "ask.placeType", null);
        }
        if (RadiusNormalizer.resolve(slots.radiusMeters(), slots.walkingMinutes()) instanceof RadiusNormalizer.Invalid) {
            return Questions.ask(ctx, call, "radius", "ask.rephrase", null);
        }
        if (slots.region() != null) {
            return search(ctx, new IntentCall(Intent.PLACE_SEARCH, Confidence.HIGH, slots));
        }
        return Questions.askLocation(ctx, call, what);
    }

    /** 위치 요청에 기기 좌표로 답한 경우. 좌표는 검색에만 쓰고 기억에 남기지 않는다. */
    public TurnOutcome nearbyAt(TurnContext ctx, IntentCall call, double latitude, double longitude) {
        Slots slots = call.slots();
        String what = what(slots);
        String query = what == null ? null : queryOrNull(what);
        if (query == null) {
            return Questions.ask(ctx, call, "placeType", "ask.placeType", null);
        }
        var radius = RadiusNormalizer.resolve(slots.radiusMeters(), slots.walkingMinutes());
        if (radius instanceof RadiusNormalizer.Invalid) {
            return Questions.ask(ctx, call, "radius", "ask.rephrase", null);
        }

        ctx.ensureActive();
        List<PlaceResponse> places;
        try {
            places = placeService.searchText(ctx.userId(), query, latitude, longitude);
        } catch (RuntimeException exception) {
            return ToolFailures.toOutcome(exception, ErrorCode.PLACES_PROVIDER_UNAVAILABLE);
        }

        RadiusNormalizer.Radius chosen = null;
        if (radius instanceof RadiusNormalizer.Valid valid) {
            chosen = valid.radius();
            int meters = chosen.meters();
            places = places.stream()
                .filter(place -> RadiusNormalizer.within(place.latitude(), place.longitude(), latitude, longitude, meters))
                .toList();
        }
        return showPlaces(ctx, call, what, places, chosen);
    }

    /** 위치 요청에 지역을 문장으로 답한 경우: 그 지역의 장소 검색으로 바꾼다. */
    public TurnOutcome nearbyInRegion(TurnContext ctx, IntentCall call, String region) {
        if (region == null) {
            return Questions.askLocation(ctx, call, what(call.slots()));
        }
        return search(ctx, new IntentCall(Intent.PLACE_SEARCH, Confidence.HIGH, call.slots().withRegion(region)));
    }

    /** 앞서 보여 준 장소의 영업시간·주소·평점. */
    public TurnOutcome detail(TurnContext ctx, IntentCall call) {
        ReferenceResolver.Result target = ReferenceResolver.resolve(ctx, call.slots().place());
        if (target instanceof ReferenceResolver.Found found) {
            return detailOf(ctx, call, found.placeId());
        }
        if (target instanceof ReferenceResolver.Ambiguous ambiguous) {
            List<Questions.Option> options = ambiguous.candidates().stream()
                .map(item -> new Questions.Option(ChoiceKind.PLACE, item.placeId(),
                    Templates.of("choice.place", "name", item.name(), "address", null)))
                .toList();
            String hint = call.slots().place() == null ? null : call.slots().place().hint();
            return Questions.choose(ctx, call, "place", Templates.of("ask.place", "text", hint), options);
        }
        String text = call.slots().place() == null ? null : call.slots().place().hint();
        return Questions.ask(ctx, call, "place", "ask.reference", text);
    }

    /** 장소 ID가 정해진 상세 조회(선택지로 고른 경우 포함). */
    public TurnOutcome detailOf(TurnContext ctx, IntentCall call, String placeId) {
        ctx.ensureActive();
        PlaceResponse place;
        try {
            place = placeService.getPlaceDetails(ctx.userId(), placeId);
        } catch (RuntimeException exception) {
            return ToolFailures.toOutcome(exception, ErrorCode.PLACES_PROVIDER_UNAVAILABLE);
        }

        ctx.memory().setSelectedPlaceId(placeId);
        ctx.memory().setLastAction(new LastAction(Intent.PLACE_DETAIL, call.slots()));

        TemplateMessage message = "hours".equals(call.slots().detailField())
            ? Templates.of("place.hours", "name", place.name(), "openingHours", place.openingHours())
            : Templates.of("place.detail", "name", place.name(), "address", place.address(),
                "rating", place.rating(), "openingHours", place.openingHours());

        Map<String, Object> data = new LinkedHashMap<>();
        data.put("place", place);
        return TurnOutcome.completed(message, AppActions.supplemental(ctx, "map.showPlaceDetail", data));
    }

    private TurnOutcome showPlaces(
        TurnContext ctx, IntentCall call, String label, List<PlaceResponse> found, RadiusNormalizer.Radius radius
    ) {
        ctx.memory().setLastAction(new LastAction(call.intent(), call.slots()));
        List<PlaceResponse> places = found.stream().filter(place -> place.id() != null).limit(MAX_PLACES).toList();
        if (places.isEmpty()) {
            return TurnOutcome.completed(Templates.of("place.empty", "label", label));
        }

        String resultSetId = ServerIds.newId("rs_");
        List<PlaceItem> items = places.stream().map(place -> new PlaceItem(place.id(), place.name())).toList();
        ctx.memory().addResultSet(new ResultSet(resultSetId, label, items, false));
        ctx.memory().setSelectedPlaceId(null);

        Integer radiusMeters = radius == null ? null : radius.meters();
        Integer walkingMinutes = radius == null ? null : radius.walkingMinutes();
        Map<String, Object> data = new LinkedHashMap<>();
        data.put("resultSetId", resultSetId);
        data.put("radiusMeters", radiusMeters);
        data.put("walkingMinutes", walkingMinutes);
        data.put("places", places);

        return TurnOutcome.needsAppAction(AppActions.primary(ctx, "map.showPlaces", data, resultSetId,
            Templates.of("place.found", "count", places.size(), "label", label,
                "radiusMeters", radiusMeters, "walkingMinutes", walkingMinutes),
            Templates.of("place.showFailed")));
    }

    private static String what(Slots slots) {
        if (slots.placeType() != null) {
            return slots.placeType();
        }
        return slots.query();
    }

    // 검색 API와 같은 검증(앞뒤 공백 제거, 1~100자). 통과하지 못하면 도구를 부르지 않는다.
    private static String queryOrNull(String raw) {
        try {
            return PlaceQueryNormalizer.normalize(raw);
        } catch (BusinessException exception) {
            return null;
        }
    }
}
