package com.tripbler.backend.assistant.intent;

import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.stereotype.Component;

import com.tripbler.backend.assistant.engine.AppActions;
import com.tripbler.backend.assistant.engine.Questions;
import com.tripbler.backend.assistant.engine.Templates;
import com.tripbler.backend.assistant.engine.TurnContext;
import com.tripbler.backend.assistant.engine.TurnOutcome;
import com.tripbler.backend.assistant.interpret.Interpretation.IntentCall;
import com.tripbler.backend.assistant.normalize.ScreenNormalizer;

/** 화면 열기. 화면 이름을 허용 목록으로 검증해 tab.open·screen.open 지시를 만든다. */
@Component
public class AppOpenIntentHandler {

    public TurnOutcome open(TurnContext ctx, IntentCall call) {
        ScreenNormalizer.Target target = ScreenNormalizer.resolve(call.slots().screen()).orElse(null);
        if (target == null) {
            return Questions.ask(ctx, call, "screen", "ask.target", call.slots().screen());
        }
        Map<String, Object> data = new LinkedHashMap<>();
        data.put(target.dataKey(), target.name());
        return TurnOutcome.needsAppAction(AppActions.primary(ctx, target.actionType(), data, null,
            Templates.of("app.opened", "target", target.name()),
            Templates.of("app.openFailed", "target", target.name())));
    }
}
