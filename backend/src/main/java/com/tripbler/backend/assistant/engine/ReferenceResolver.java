package com.tripbler.backend.assistant.engine;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

import com.tripbler.backend.assistant.interpret.Interpretation.PlaceRef;
import com.tripbler.backend.assistant.memory.ConversationMemory.PlaceItem;
import com.tripbler.backend.assistant.memory.ConversationMemory.ResultSet;

/**
 * "두 번째 거", "거기", "아까 그 카페"를 실제 장소 ID로 바꾼다. 추측하지 않고, 규칙으로 하나를 정하지 못하면 되묻는다.
 *
 * <ul>
 *   <li>순번: 앱이 보낸 화면 목록(보이는 순서)의 그 순번. 목록이 없거나 범위 밖이면 되묻기.</li>
 *   <li>거기: 화면에서 선택한 장소 → 이 대화에서 고른 장소 → 화면 목록이 1개면 그 장소 → 되묻기.</li>
 *   <li>아까 그것: 보관한 결과 목록을 최근 순으로 찾아 하나면 사용, 여럿이면 선택지.</li>
 * </ul>
 * 장소 ID는 화면 목록이나 서버가 보관한 결과에서만 온다. LLM이 쓴 ID는 받지 않는다.
 */
public final class ReferenceResolver {

    static final int MAX_PLACE_CHOICES = 5;

    public sealed interface Result permits Found, Ambiguous, Missing {
    }

    public record Found(String placeId) implements Result {
    }

    public record Ambiguous(List<PlaceItem> candidates) implements Result {
    }

    public record Missing() implements Result {
    }

    private ReferenceResolver() {
    }

    public static Result resolve(TurnContext ctx, PlaceRef ref) {
        String type = ref == null ? "selected" : ref.type();
        return switch (type) {
            case "ordinal" -> ordinal(ctx, ref.index());
            case "earlier" -> earlier(ctx, ref.hint());
            default -> selected(ctx);
        };
    }

    private static Result ordinal(TurnContext ctx, Integer index) {
        List<String> screen = ctx.screenPlaceIds();
        if (index == null || index < 1 || index > screen.size()) {
            return new Missing();
        }
        return new Found(screen.get(index - 1));
    }

    private static Result selected(TurnContext ctx) {
        if (ctx.screenSelectedPlaceId() != null) {
            return new Found(ctx.screenSelectedPlaceId());
        }
        String remembered = ctx.memory().selectedPlaceId();
        if (remembered != null && (ctx.screenPlaceIds().contains(remembered) || ctx.memory().knowsPlace(remembered))) {
            return new Found(remembered);
        }
        if (ctx.screenPlaceIds().size() == 1) {
            return new Found(ctx.screenPlaceIds().get(0));
        }
        return new Missing();
    }

    private static Result earlier(TurnContext ctx, String hint) {
        String needle = hint == null ? "" : hint.strip().toLowerCase(Locale.ROOT);
        Map<String, PlaceItem> matches = new LinkedHashMap<>();
        for (ResultSet set : ctx.memory().resultSets()) {
            boolean labelMatches = !needle.isEmpty() && set.label() != null
                && set.label().toLowerCase(Locale.ROOT).contains(needle);
            for (PlaceItem item : set.items()) {
                boolean nameMatches = !needle.isEmpty() && item.name() != null
                    && item.name().toLowerCase(Locale.ROOT).contains(needle);
                if (nameMatches || labelMatches) {
                    matches.putIfAbsent(item.placeId(), item);
                }
            }
            if (!matches.isEmpty()) {
                // 가장 최근 목록에서 찾았으면 그 목록 안에서만 고른다.
                break;
            }
        }
        if (matches.size() == 1) {
            return new Found(matches.keySet().iterator().next());
        }
        if (matches.isEmpty()) {
            return new Missing();
        }
        List<PlaceItem> candidates = new ArrayList<>(matches.values());
        return new Ambiguous(candidates.subList(0, Math.min(MAX_PLACE_CHOICES, candidates.size())));
    }
}
