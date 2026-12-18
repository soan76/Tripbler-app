package com.tripbler.backend.assistant.normalize;

import java.util.Locale;
import java.util.Map;
import java.util.Optional;

import com.tripbler.backend.assistant.interpret.Interpretation.Slot;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.crypto.domain.CryptoCoin;

/** 코인 이름·약어를 서버 코인 목록({@link CryptoCoin})의 코인으로 바꾼다. 목록 밖이면 지원하지 않는 코인이다. */
public final class CoinNormalizer {

    private static final Map<String, String> KOREAN_NAMES = Map.of(
        "비트코인", "BTC",
        "이더리움", "ETH",
        "이더", "ETH",
        "솔라나", "SOL",
        "리플", "XRP",
        "도지코인", "DOGE",
        "도지", "DOGE",
        "에이다", "ADA",
        "카르다노", "ADA",
        "대시", "DASH");

    private CoinNormalizer() {
    }

    public static Optional<CryptoCoin> resolve(Slot slot) {
        if (slot == null) {
            return Optional.empty();
        }
        Optional<CryptoCoin> fromText = lookup(slot.text());
        return fromText.isPresent() ? fromText : lookup(slot.value());
    }

    private static Optional<CryptoCoin> lookup(String raw) {
        if (raw == null || raw.isBlank()) {
            return Optional.empty();
        }
        String key = raw.strip().toLowerCase(Locale.ROOT).replaceAll("\\s+", "");
        String symbol = KOREAN_NAMES.getOrDefault(key, key);
        try {
            return Optional.of(CryptoCoin.resolve(symbol));
        } catch (BusinessException exception) {
            return Optional.empty();
        }
    }
}
