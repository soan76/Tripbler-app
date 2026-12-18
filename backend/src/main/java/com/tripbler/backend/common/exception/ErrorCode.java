package com.tripbler.backend.common.exception;

import org.springframework.http.HttpStatus;

public enum ErrorCode {

    METHOD_NOT_ALLOWED(
        HttpStatus.METHOD_NOT_ALLOWED,
        "METHOD_NOT_ALLOWED",
        "지원하지 않는 HTTP 메서드입니다."
    ),

    TOO_MANY_REQUESTS(
        HttpStatus.TOO_MANY_REQUESTS,
        "TOO_MANY_REQUESTS",
        "요청이 너무 많습니다. 잠시 후 다시 시도해 주세요."
    ),

    INVALID_REQUEST(
        HttpStatus.BAD_REQUEST,
        "INVALID_REQUEST",
        "요청값이 올바르지 않습니다."
    ),

    PAYLOAD_TOO_LARGE(
        HttpStatus.CONTENT_TOO_LARGE,
        "PAYLOAD_TOO_LARGE",
        "요청 크기가 허용 한도를 넘었습니다."
    ),

    UNSUPPORTED_MEDIA_TYPE(
        HttpStatus.UNSUPPORTED_MEDIA_TYPE,
        "UNSUPPORTED_MEDIA_TYPE",
        "지원하지 않는 요청 형식입니다."
    ),

    INVALID_CURRENCY_CODE(
        HttpStatus.BAD_REQUEST,
        "INVALID_CURRENCY_CODE",
        "통화 코드가 올바르지 않습니다."
    ),

    TARGET_CURRENCY_REQUIRED(
        HttpStatus.BAD_REQUEST,
        "TARGET_CURRENCY_REQUIRED",
        "조회할 대상 통화를 하나 이상 입력해야 합니다."
    ),

    DUPLICATE_LOGIN_ID(
        HttpStatus.CONFLICT,
        "DUPLICATE_LOGIN_ID",
        "이미 사용 중인 아이디입니다."
    ),

    DUPLICATE_NICKNAME(
        HttpStatus.CONFLICT,
        "DUPLICATE_NICKNAME",
        "이미 사용 중인 닉네임입니다."
    ),

    USER_NOT_FOUND(
        HttpStatus.NOT_FOUND,
        "USER_NOT_FOUND",
        "사용자를 찾을 수 없습니다."
    ),

    RESOURCE_NOT_FOUND(
        HttpStatus.NOT_FOUND,
        "RESOURCE_NOT_FOUND",
        "요청한 리소스를 찾을 수 없습니다."
    ),

    INVALID_CREDENTIALS(
        HttpStatus.UNAUTHORIZED,
        "INVALID_CREDENTIALS",
        "아이디 또는 비밀번호가 올바르지 않습니다."
    ),

    CURRENT_PASSWORD_MISMATCH(
        HttpStatus.BAD_REQUEST,
        "CURRENT_PASSWORD_MISMATCH",
        "현재 비밀번호가 올바르지 않습니다."
    ),

    NEW_PASSWORD_SAME_AS_CURRENT(
        HttpStatus.BAD_REQUEST,
        "NEW_PASSWORD_SAME_AS_CURRENT",
        "새 비밀번호는 현재 비밀번호와 다르게 설정해 주세요."
    ),

    DUPLICATE_USER_FIELD(
        HttpStatus.CONFLICT,
        "DUPLICATE_USER_FIELD",
        "이미 사용 중인 아이디 또는 닉네임입니다."
    ),

    UNAUTHORIZED(
        HttpStatus.UNAUTHORIZED,
        "UNAUTHORIZED",
        "인증이 필요합니다."
    ),

    FORBIDDEN(
        HttpStatus.FORBIDDEN,
        "FORBIDDEN",
        "접근 권한이 없습니다."
    ),

    SOCIAL_ACCOUNT_ALREADY_LINKED(
        HttpStatus.CONFLICT,
        "SOCIAL_ACCOUNT_ALREADY_LINKED",
        "이미 해당 플랫폼 계정이 연동되어 있습니다."
    ),

    SOCIAL_ACCOUNT_USED_BY_ANOTHER_USER(
        HttpStatus.CONFLICT,
        "SOCIAL_ACCOUNT_USED_BY_ANOTHER_USER",
        "해당 플랫폼 계정은 다른 사용자에게 이미 연동되어 있습니다."
    ),

    INVALID_SOCIAL_TOKEN(
        HttpStatus.UNAUTHORIZED,
        "INVALID_SOCIAL_TOKEN",
        "외부 플랫폼 인증 정보가 올바르지 않습니다."
    ),

    INVALID_REFRESH_TOKEN(
        HttpStatus.UNAUTHORIZED,
        "INVALID_REFRESH_TOKEN",
        "Refresh Token이 유효하지 않습니다."
    ),

    EXPIRED_REFRESH_TOKEN(
        HttpStatus.UNAUTHORIZED,
        "EXPIRED_REFRESH_TOKEN",
        "Refresh Token이 만료되었습니다."
    ),

    EXCHANGE_PROVIDER_UNAVAILABLE(
        HttpStatus.SERVICE_UNAVAILABLE,
        "EXCHANGE_PROVIDER_UNAVAILABLE",
        "현재 환율 제공 서비스를 이용할 수 없습니다."
    ),

    CRYPTO_PROVIDER_UNAVAILABLE(
        HttpStatus.SERVICE_UNAVAILABLE,
        "CRYPTO_PROVIDER_UNAVAILABLE",
        "현재 암호화폐 시세 제공 서비스를 이용할 수 없습니다. 잠시 후 다시 시도해 주세요."
    ),

    TRANSLATION_PROVIDER_UNAVAILABLE(
        HttpStatus.SERVICE_UNAVAILABLE,
        "TRANSLATION_PROVIDER_UNAVAILABLE",
        "현재 번역 서비스를 이용할 수 없습니다. 잠시 후 다시 시도해 주세요."
    ),

    // 요청한 번역 모델이 서버의 사용 가능한 목록에 없음. 앱은 목록을 다시 받는다.
    TRANSLATION_MODEL_NOT_AVAILABLE(
        HttpStatus.BAD_REQUEST,
        "TRANSLATION_MODEL_NOT_AVAILABLE",
        "선택한 번역 모델을 지금 사용할 수 없습니다. 다른 모델을 선택해 주세요."
    ),

    PLACES_PROVIDER_UNAVAILABLE(
        HttpStatus.SERVICE_UNAVAILABLE,
        "PLACES_PROVIDER_UNAVAILABLE",
        "현재 장소 정보 제공 서비스를 이용할 수 없습니다. 잠시 후 다시 시도해 주세요."
    ),

    // 시간대 조회(GET /api/v1/places/timezone). 계약: docs/places-timezone-api.md
    INVALID_COORDINATES(
        HttpStatus.BAD_REQUEST,
        "INVALID_COORDINATES",
        "좌표가 올바르지 않습니다. 위도는 -90~90, 경도는 -180~180 사이의 숫자여야 합니다."
    ),

    TIME_ZONE_NOT_FOUND(
        HttpStatus.NOT_FOUND,
        "TIME_ZONE_NOT_FOUND",
        "이 위치의 시간대를 찾을 수 없습니다."
    ),

    // 시간대 경계 데이터를 불러오지 못한 경우. 외부 호출은 없지만 계약(502)을 유지한다.
    TIME_ZONE_UNAVAILABLE(
        HttpStatus.BAD_GATEWAY,
        "TIME_ZONE_UNAVAILABLE",
        "지금은 시간대를 확인할 수 없습니다. 잠시 후 다시 시도해 주세요."
    ),

    // 일정 서버 백업(/api/v1/schedule-backups). 계약: docs/schedule-backup-api.md
    INVALID_SCHEDULE_BACKUP(
        HttpStatus.BAD_REQUEST,
        "INVALID_SCHEDULE_BACKUP",
        "일정 백업 요청이 올바르지 않습니다."
    ),

    UNSUPPORTED_SCHEDULE_BACKUP_VERSION(
        HttpStatus.BAD_REQUEST,
        "UNSUPPORTED_SCHEDULE_BACKUP_VERSION",
        "지원하지 않는 일정 백업 형식입니다."
    ),

    INVALID_CONSENT_VERSION(
        HttpStatus.BAD_REQUEST,
        "INVALID_CONSENT_VERSION",
        "동의 문구 버전이 올바르지 않습니다."
    ),

    SCHEDULE_BACKUP_CONSENT_REQUIRED(
        HttpStatus.FORBIDDEN,
        "SCHEDULE_BACKUP_CONSENT_REQUIRED",
        "일정을 서버에 백업하려면 먼저 동의해 주세요."
    ),

    SCHEDULE_BACKUP_LIMIT_REACHED(
        HttpStatus.CONFLICT,
        "SCHEDULE_BACKUP_LIMIT_REACHED",
        "서버 저장 개수 한도에 도달했습니다."
    ),

    SCHEDULE_BACKUP_NOT_FOUND(
        HttpStatus.NOT_FOUND,
        "SCHEDULE_BACKUP_NOT_FOUND",
        "일정 백업을 찾을 수 없습니다."
    ),

    SCHEDULE_BACKUP_TOO_LARGE(
        HttpStatus.CONTENT_TOO_LARGE,
        "SCHEDULE_BACKUP_TOO_LARGE",
        "일정 백업이 허용 크기를 넘었습니다."
    ),

    // 만들기 요청에 Content-Length가 없음(chunked 등). 본문 읽기 시간 상한이 chunk 머리 해석 중에는 듣지 않아
    // 길이를 알리지 않은 본문은 읽지 않고 거절한다. 앱은 모르는 code라 일반 실패로 보인다.
    SCHEDULE_BACKUP_LENGTH_REQUIRED(
        HttpStatus.LENGTH_REQUIRED,
        "SCHEDULE_BACKUP_LENGTH_REQUIRED",
        "일정 백업 요청에 본문 길이가 없습니다."
    ),

    // 만들기 요청 본문을 시간 상한 안에 다 받지 못함(느린 연결·느린 본문). 앱은 모르는 code라 일반 실패로 보인다.
    SCHEDULE_BACKUP_UPLOAD_TIMEOUT(
        HttpStatus.REQUEST_TIMEOUT,
        "SCHEDULE_BACKUP_UPLOAD_TIMEOUT",
        "일정 백업을 제시간에 받지 못했습니다. 연결 상태를 확인하고 다시 시도해 주세요."
    ),

    SCHEDULE_BACKUP_UNREADABLE(
        HttpStatus.INTERNAL_SERVER_ERROR,
        "SCHEDULE_BACKUP_UNREADABLE",
        "저장된 일정 백업을 읽지 못했습니다."
    ),

    SCHEDULE_BACKUP_UNAVAILABLE(
        HttpStatus.SERVICE_UNAVAILABLE,
        "SCHEDULE_BACKUP_UNAVAILABLE",
        "지금은 일정 서버 백업을 사용할 수 없습니다."
    ),

    INVALID_FIND_ID_VERIFICATION_CODE(
        HttpStatus.BAD_REQUEST,
        "INVALID_FIND_ID_VERIFICATION_CODE",
        "인증코드가 올바르지 않거나 만료되었습니다. 새 인증코드를 요청해 주세요."
    ),

    INVALID_PROFILE_IMAGE(
        HttpStatus.BAD_REQUEST,
        "INVALID_PROFILE_IMAGE",
        "올바르지 않은 프로필 이미지입니다."
    ),

    PROFILE_IMAGE_STORAGE_FAILED(
        HttpStatus.INTERNAL_SERVER_ERROR,
        "PROFILE_IMAGE_STORAGE_FAILED",
        "프로필 이미지 처리에 실패했습니다."
    ),

    INVALID_PASSWORD_RESET_VERIFICATION_CODE(
        HttpStatus.BAD_REQUEST,
        "INVALID_PASSWORD_RESET_VERIFICATION_CODE",
        "인증코드가 올바르지 않거나 만료되었습니다. 새 인증코드를 요청해 주세요."
    ),

    INVALID_PASSWORD_RESET_TOKEN(
        HttpStatus.UNAUTHORIZED,
        "INVALID_PASSWORD_RESET_TOKEN",
        "비밀번호 재설정 인증 정보가 유효하지 않습니다."
    ),

    EXPIRED_PASSWORD_RESET_TOKEN(
        HttpStatus.UNAUTHORIZED,
        "EXPIRED_PASSWORD_RESET_TOKEN",
        "비밀번호 재설정 인증이 만료되었습니다. 다시 인증해 주세요."
    ),

    DUTY_FREE_COUNTRY_NOT_SUPPORTED(
        HttpStatus.NOT_FOUND,
        "DUTY_FREE_COUNTRY_NOT_SUPPORTED",
        "면세 규칙을 제공하지 않는 나라입니다."
    ),

    // AI 집사: 없는·만료된·다른 사용자의 대화(구분하지 않음). 계약: docs/assistant-api/limits-and-errors.md
    ASSISTANT_CONVERSATION_NOT_FOUND(
        HttpStatus.NOT_FOUND,
        "ASSISTANT_CONVERSATION_NOT_FOUND",
        "대화를 찾을 수 없습니다. 새 대화로 다시 시도해 주세요."
    ),

    // AI 집사 기능이 꺼졌거나 LLM 키가 없음.
    ASSISTANT_UNAVAILABLE(
        HttpStatus.SERVICE_UNAVAILABLE,
        "ASSISTANT_UNAVAILABLE",
        "지금은 AI 집사를 사용할 수 없습니다."
    ),

    INTERNAL_SERVER_ERROR(
        HttpStatus.INTERNAL_SERVER_ERROR,
        "INTERNAL_SERVER_ERROR",
        "서버 내부 오류가 발생했습니다."
    );


    private final HttpStatus status;
    private final String code;
    private final String message;

    ErrorCode(
        HttpStatus status,
        String code,
        String message
    ) {
        this.status = status;
        this.code = code;
        this.message = message;
    }

    public HttpStatus getStatus() {
        return status;
    }

    public String getCode() {
        return code;
    }

    public String getMessage() {
        return message;
    }
}
