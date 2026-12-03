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
