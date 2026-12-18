package com.tripbler.backend.assistant.intent;

import java.math.BigDecimal;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.springframework.stereotype.Component;

import com.tripbler.backend.assistant.engine.AppActions;
import com.tripbler.backend.assistant.engine.Questions;
import com.tripbler.backend.assistant.engine.Templates;
import com.tripbler.backend.assistant.engine.TurnContext;
import com.tripbler.backend.assistant.engine.TurnOutcome;
import com.tripbler.backend.assistant.interpret.Interpretation.IntentCall;
import com.tripbler.backend.assistant.interpret.Interpretation.Slot;
import com.tripbler.backend.assistant.interpret.Interpretation.Slots;
import com.tripbler.backend.assistant.memory.ConversationMemory.LastAction;
import com.tripbler.backend.assistant.memory.PendingAction.ChoiceKind;
import com.tripbler.backend.assistant.normalize.AmountNormalizer;
import com.tripbler.backend.assistant.normalize.CurrencyNormalizer;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.exchange.dto.ExchangeRateResponse;
import com.tripbler.backend.exchange.service.ExchangeService;

/**
 * 환율 계산과 환율 조회. 서버는 환율 하나만 조회해 넘기고 금액 계산은 앱이 환율 화면과 같은 공식으로 한다.
 * 환율의 기준 시각·stale·출처는 ExchangeService 응답을 그대로 옮긴다. 환율은 매번 다시 조회한다(기존 캐시 적용).
 */
@Component
public class ExchangeIntentHandler {

    private final ExchangeService exchangeService;

    public ExchangeIntentHandler(ExchangeService exchangeService) {
        this.exchangeService = exchangeService;
    }

    public TurnOutcome convert(TurnContext ctx, IntentCall call) {
        Slots slots = call.slots();

        BigDecimal amount = AmountNormalizer.resolve(slots.amount()).orElse(null);
        if (amount == null) {
            return Questions.ask(ctx, call, "amount", "ask.amount", text(slots.amount()));
        }

        Currency from = currency(ctx, call, "fromCurrency", slots.fromCurrency());
        if (from.question() != null) {
            return from.question();
        }

        Currency to;
        if (slots.toCurrency() != null && !slots.toCurrency().isEmpty()) {
            to = currency(ctx, call, "toCurrency", slots.toCurrency());
            if (to.question() != null) {
                return to.question();
            }
        } else {
            String fallback = defaultTarget(ctx, from.code());
            if (fallback == null) {
                return Questions.ask(ctx, call, "toCurrency", "ask.currency", null);
            }
            to = new Currency(fallback, null);
        }

        if (from.code().equals(to.code())) {
            // 두 통화가 같으면 조회하지 않고 바꿀 통화를 묻는다.
            return Questions.ask(ctx, call, "toCurrency", "ask.currency", text(slots.toCurrency()));
        }

        ctx.ensureActive();
        ExchangeRateResponse rates;
        try {
            rates = exchangeService.getRates(from.code(), to.code());
        } catch (RuntimeException exception) {
            return ToolFailures.toOutcome(exception, ErrorCode.EXCHANGE_PROVIDER_UNAVAILABLE);
        }
        BigDecimal rate = rates.rates() == null ? null : rates.rates().get(to.code());
        if (rate == null || rate.signum() <= 0) {
            return TurnOutcome.failed(ErrorCode.EXCHANGE_PROVIDER_UNAVAILABLE.getCode());
        }

        Slots resolved = slots.withCurrencySlot("fromCurrency", from.code()).withCurrencySlot("toCurrency", to.code());
        ctx.memory().setLastAction(new LastAction(call.intent(), withAmount(resolved, amount)));

        Map<String, Object> data = new LinkedHashMap<>();
        data.put("amount", amount);
        data.put("fromCurrency", from.code());
        data.put("toCurrency", to.code());
        data.put("rate", rate);
        data.put("rateDate", rates.rateDate());
        data.put("fetchedAt", rates.fetchedAt());
        data.put("stale", rates.stale());
        data.put("source", rates.source());
        return TurnOutcome.needsAppAction(AppActions.primary(ctx, "exchange.calculate", data, null,
            Templates.of("exchange.converted"), Templates.of("exchange.calculateFailed")));
    }

    /** "오늘 유로 환율": 그 통화 1단위가 선호 통화로 얼마인지. */
    public TurnOutcome rate(TurnContext ctx, IntentCall call) {
        Slots slots = call.slots();
        Slot asked = slots.currency() != null ? slots.currency() : slots.fromCurrency();
        Currency base = currency(ctx, call, "currency", asked);
        if (base.question() != null) {
            return base.question();
        }
        String target = ctx.preferredCurrency();
        if (base.code().equals(target)) {
            target = CurrencyNormalizer.singleTravelCurrency(ctx.travelCountries());
            if (target == null || target.equals(base.code())) {
                return Questions.ask(ctx, call, "currency", "ask.currency", text(asked));
            }
        }

        ctx.ensureActive();
        ExchangeRateResponse rates;
        try {
            rates = exchangeService.getRates(base.code(), target);
        } catch (RuntimeException exception) {
            return ToolFailures.toOutcome(exception, ErrorCode.EXCHANGE_PROVIDER_UNAVAILABLE);
        }
        BigDecimal rate = rates.rates() == null ? null : rates.rates().get(target);
        if (rate == null || rate.signum() <= 0) {
            return TurnOutcome.failed(ErrorCode.EXCHANGE_PROVIDER_UNAVAILABLE.getCode());
        }

        ctx.memory().setLastAction(new LastAction(call.intent(), slots.withCurrencySlot("currency", base.code())));
        return TurnOutcome.completed(Templates.of("exchange.rate",
            "base", base.code(), "target", target, "rate", rate, "rateDate", rates.rateDate(),
            "fetchedAt", rates.fetchedAt(), "stale", rates.stale(), "source", rates.source()));
    }

    /** 바꿀 통화 기본값: 원래 통화가 선호 통화가 아니면 선호 통화, 같으면 여행 나라 통화(하나일 때만). */
    private static String defaultTarget(TurnContext ctx, String from) {
        String preferred = ctx.preferredCurrency();
        if (!from.equals(preferred)) {
            return CurrencyNormalizer.code(preferred);
        }
        String travel = CurrencyNormalizer.singleTravelCurrency(ctx.travelCountries());
        return travel != null && !travel.equals(from) ? travel : null;
    }

    /** 정한 통화 코드 또는 되묻기 응답. */
    private record Currency(String code, TurnOutcome question) {
    }

    private static Currency currency(TurnContext ctx, IntentCall call, String slotName, Slot slot) {
        CurrencyNormalizer.Result result = CurrencyNormalizer.resolve(slot, ctx.travelCountries());
        if (result instanceof CurrencyNormalizer.Resolved resolved) {
            return new Currency(resolved.code(), null);
        }
        if (result instanceof CurrencyNormalizer.Ambiguous ambiguous) {
            List<Questions.Option> options = ambiguous.candidates().stream()
                .map(code -> new Questions.Option(ChoiceKind.CURRENCY, code, Templates.of("choice.currency", "currency", code)))
                .toList();
            return new Currency(null, Questions.choose(ctx, call, slotName,
                Templates.of("ask.currency", "text", text(slot)), options));
        }
        return new Currency(null, Questions.ask(ctx, call, slotName, "ask.currency", text(slot)));
    }

    private static Slots withAmount(Slots slots, BigDecimal amount) {
        String plain = amount.toPlainString();
        return slots.overlay(Slots.amountOnly(plain));
    }

    private static String text(Slot slot) {
        return slot == null ? null : slot.text();
    }
}
