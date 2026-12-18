package com.tripbler.backend.assistant.intent;

import org.springframework.stereotype.Component;

import com.tripbler.backend.assistant.engine.Questions;
import com.tripbler.backend.assistant.engine.Templates;
import com.tripbler.backend.assistant.engine.TurnContext;
import com.tripbler.backend.assistant.engine.TurnOutcome;
import com.tripbler.backend.assistant.interpret.Interpretation.IntentCall;
import com.tripbler.backend.assistant.interpret.Interpretation.Slot;
import com.tripbler.backend.assistant.interpret.Interpretation.Slots;
import com.tripbler.backend.assistant.memory.ConversationMemory.LastAction;
import com.tripbler.backend.assistant.normalize.CoinNormalizer;
import com.tripbler.backend.assistant.normalize.CurrencyNormalizer;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.crypto.domain.CryptoCoin;
import com.tripbler.backend.crypto.dto.CryptoPriceResponse;
import com.tripbler.backend.crypto.service.CryptoService;

/** 암호화폐 시세. 1단계는 KRW 시세만 답한다(다른 통화를 말하면 unsupported.cryptoCurrency). */
@Component
public class CryptoIntentHandler {

    static final String PRICE_CURRENCY = "KRW";

    private final CryptoService cryptoService;

    public CryptoIntentHandler(CryptoService cryptoService) {
        this.cryptoService = cryptoService;
    }

    public TurnOutcome price(TurnContext ctx, IntentCall call) {
        Slots slots = call.slots();
        if (slots.coin() == null || slots.coin().isEmpty()) {
            return Questions.ask(ctx, call, "coin", "ask.coin", null);
        }
        CryptoCoin coin = CoinNormalizer.resolve(slots.coin()).orElse(null);
        if (coin == null) {
            return TurnOutcome.unsupported(Templates.of("unsupported.coin", "text", text(slots.coin())));
        }
        Slot asked = slots.cryptoCurrency();
        if (asked != null && !asked.isEmpty()) {
            CurrencyNormalizer.Result result = CurrencyNormalizer.resolve(asked, ctx.travelCountries());
            boolean krw = result instanceof CurrencyNormalizer.Resolved resolved && PRICE_CURRENCY.equals(resolved.code());
            if (!krw) {
                return TurnOutcome.unsupported(Templates.of("unsupported.cryptoCurrency", "text", text(asked)));
            }
        }

        ctx.ensureActive();
        CryptoPriceResponse price;
        try {
            price = cryptoService.getCurrentPrice(coin.symbol(), PRICE_CURRENCY);
        } catch (RuntimeException exception) {
            return ToolFailures.toOutcome(exception, ErrorCode.CRYPTO_PROVIDER_UNAVAILABLE);
        }

        ctx.memory().setLastAction(new LastAction(call.intent(), slots));
        return TurnOutcome.completed(Templates.of("crypto.price",
            "symbol", price.symbol(), "currency", price.currency(), "price", price.price(),
            "fetchedAt", price.fetchedAt(), "stale", price.stale()));
    }

    private static String text(Slot slot) {
        return slot == null ? null : slot.text();
    }
}
