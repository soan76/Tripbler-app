package com.tripbler.backend.assistant.normalize;

import java.util.Locale;
import java.util.Optional;

/**
 * 화면 이름을 앱 실행 지시로 바꾼다. 허용 목록 밖이면 빈 값이다.
 * 나침반은 따로 화면이 없어 지도 탭이고, 카메라·사진 번역은 모두 사진 번역 화면이다.
 */
public final class ScreenNormalizer {

    /** @param actionType tab.open 또는 screen.open, name은 그 지시의 tab·screen 값 */
    public record Target(String actionType, String name) {
        public String dataKey() {
            return "tab.open".equals(actionType) ? "tab" : "screen";
        }
    }

    private ScreenNormalizer() {
    }

    public static Optional<Target> resolve(String screen) {
        if (screen == null) {
            return Optional.empty();
        }
        return switch (screen.strip().toLowerCase(Locale.ROOT)) {
            case "exchange" -> tab("exchange");
            case "map", "compass" -> tab("map");
            case "translation" -> tab("translation");
            case "schedule" -> tab("schedule");
            case "duty_free" -> tab("duty_free");
            case "photo_translation", "camera" -> Optional.of(new Target("screen.open", "photo_translation"));
            case "voice_translation" -> Optional.of(new Target("screen.open", "voice_translation"));
            default -> Optional.empty();
        };
    }

    private static Optional<Target> tab(String name) {
        return Optional.of(new Target("tab.open", name));
    }
}
