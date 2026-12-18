package com.tripbler.backend.assistant.intent;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import com.tripbler.backend.assistant.engine.TurnOutcome;
import com.tripbler.backend.common.exception.BusinessException;
import com.tripbler.backend.common.exception.ErrorCode;
import com.tripbler.backend.common.exception.TooManyRequestsException;

/**
 * 도구(기존 Service)의 예외를 failed 응답의 errorCode로 바꾼다. 실패를 성공으로 바꾸지 않는다.
 * 예외 메시지에는 외부 응답이 들어갈 수 있어 로그에 클래스 이름만 남긴다.
 */
final class ToolFailures {

    private static final Logger log = LoggerFactory.getLogger(ToolFailures.class);

    private ToolFailures() {
    }

    /**
     * @param providerCode 이 도구의 제공자 장애 코드(예: PLACES_PROVIDER_UNAVAILABLE). 분류하지 못한 오류도 이 코드다.
     */
    static TurnOutcome toOutcome(RuntimeException exception, ErrorCode providerCode) {
        if (exception instanceof TooManyRequestsException limited) {
            return TurnOutcome.failed("TOOL_LIMIT_REACHED", limited.getRetryAfterSeconds());
        }
        if (exception instanceof BusinessException business) {
            ErrorCode code = business.getErrorCode();
            if (providerCode == ErrorCode.PLACES_PROVIDER_UNAVAILABLE
                && (code == ErrorCode.RESOURCE_NOT_FOUND || code == ErrorCode.INVALID_REQUEST)) {
                return TurnOutcome.failed("PLACE_NOT_FOUND");
            }
            if (code == ErrorCode.PLACES_PROVIDER_UNAVAILABLE || code == ErrorCode.EXCHANGE_PROVIDER_UNAVAILABLE
                || code == ErrorCode.CRYPTO_PROVIDER_UNAVAILABLE || code == ErrorCode.TRANSLATION_PROVIDER_UNAVAILABLE) {
                return TurnOutcome.failed(code.getCode());
            }
        }
        log.warn("집사 도구 실패: provider={} error={}", providerCode.getCode(), exception.getClass().getSimpleName());
        return TurnOutcome.failed(providerCode.getCode());
    }
}
