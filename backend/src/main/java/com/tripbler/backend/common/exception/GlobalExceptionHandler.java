package com.tripbler.backend.common.exception;

import java.time.LocalDate;
import java.util.stream.Collectors;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpHeaders;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.method.annotation.HandlerMethodValidationException;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.HttpMediaTypeNotSupportedException;
import org.springframework.web.HttpRequestMethodNotSupportedException;
import org.springframework.web.multipart.MultipartException;
import org.springframework.web.servlet.resource.NoResourceFoundException;
import org.springframework.web.multipart.MaxUploadSizeExceededException;
import org.springframework.web.multipart.support.MissingServletRequestPartException;

import jakarta.servlet.http.HttpServletRequest;

@RestControllerAdvice
public class GlobalExceptionHandler {

    private static final Logger log =
        LoggerFactory.getLogger(GlobalExceptionHandler.class);

    private static final String PHOTO_TRANSLATION_PATH = "/api/v1/translation/photo";

    // 요청 제한: 429와 함께 다시 시도할 수 있을 때까지 남은 초를 Retry-After로 알린다.
    @ExceptionHandler(TooManyRequestsException.class)
    public ResponseEntity<ErrorResponse> handleTooManyRequests(
        TooManyRequestsException exception,
        HttpServletRequest request
    ) {
        ErrorCode errorCode = exception.getErrorCode();

        // 공격 중에는 429가 대량으로 나므로 요청마다 남기는 로그는 DEBUG로 둔다.
        log.debug(
            "Rate limited: path={}, retryAfter={}",
            request.getRequestURI(),
            exception.getRetryAfterSeconds()
        );

        return ResponseEntity
            .status(errorCode.getStatus())
            .header(
                HttpHeaders.RETRY_AFTER,
                String.valueOf(exception.getRetryAfterSeconds())
            )
            .body(
                ErrorResponse.of(
                    errorCode,
                    exception.getMessage(),
                    request.getRequestURI()
                )
            );
    }

    @ExceptionHandler(BusinessException.class)
    public ResponseEntity<ErrorResponse> handleBusinessException(
        BusinessException exception,
        HttpServletRequest request
    ) {
        ErrorCode errorCode = exception.getErrorCode();

        if (exception instanceof RetrySuppressedException) {
            // 원래 실패는 이미 ERROR로 남았다. 멈춘 동안의 요청마다 ERROR·스택을 다시 남기지 않는다.
            log.debug(
                "Retry suppressed: code={}, path={}",
                errorCode.getCode(),
                request.getRequestURI()
            );
        } else if (errorCode.getStatus().is5xxServerError()) {
            log.error(
                "Business exception: code={}, message={}, path={}",
                errorCode.getCode(),
                exception.getMessage(),
                request.getRequestURI(),
                exception
            );
        } else {
            log.warn(
                "Business exception: code={}, message={}, path={}",
                errorCode.getCode(),
                exception.getMessage(),
                request.getRequestURI()
            );
        }

        ErrorResponse response = ErrorResponse.of(
            errorCode,
            exception.getMessage(),
            request.getRequestURI()
        );

        return ResponseEntity
            .status(errorCode.getStatus())
            .body(response);
    }

    // 메서드 파라미터 검증 오류를 처리한다.
    @ExceptionHandler(HandlerMethodValidationException.class)
    public ResponseEntity<ErrorResponse> handleMethodValidationException(
        HandlerMethodValidationException exception,
        HttpServletRequest request
    ) {
        String message = exception
            .getAllErrors()
            .stream()
            .map(error -> error.getDefaultMessage())
            .filter(errorMessage -> errorMessage != null)
            .distinct()
            .collect(Collectors.joining(", "));

        if (message.isBlank()) {
            message = ErrorCode.INVALID_REQUEST.getMessage();
        }

        ErrorResponse response = ErrorResponse.of(
            ErrorCode.INVALID_REQUEST,
            message,
            request.getRequestURI()
        );

        return ResponseEntity
            .badRequest()
            .body(response);
    }
    // @Valid 요청 본문 검증 오류를 처리한다.
    @ExceptionHandler(MethodArgumentNotValidException.class)
    public ResponseEntity<ErrorResponse> handleMethodArgumentNotValidException(
        MethodArgumentNotValidException exception,
        HttpServletRequest request
    ) {
        String message = exception
            .getBindingResult()
            .getAllErrors()
            .stream()
            .map(error -> error.getDefaultMessage())
            .filter(errorMessage -> errorMessage != null)
            .distinct()
            .collect(Collectors.joining(", "));

        if (message.isBlank()) {
            message = ErrorCode.INVALID_REQUEST.getMessage();
        }

        ErrorResponse response = ErrorResponse.of(
            ErrorCode.INVALID_REQUEST,
            message,
            request.getRequestURI()
        );

        return ResponseEntity
            .badRequest()
            .body(response);
    }

    // 필수 요청 파라미터가 빠지면 500 대신 400으로 응답한다.
    @ExceptionHandler(MissingServletRequestParameterException.class)
    public ResponseEntity<ErrorResponse> handleMissingRequestParameterException(
        MissingServletRequestParameterException exception,
        HttpServletRequest request
    ) {
        ErrorResponse response = ErrorResponse.of(
            ErrorCode.INVALID_REQUEST,
            "필수 요청 파라미터가 없습니다: "
                + exception.getParameterName(),
            request.getRequestURI()
        );

        return ResponseEntity
            .badRequest()
            .body(response);
    }

    // 요청 본문이 없거나 JSON 형식이 깨지면 500 대신 400으로 응답한다.
    // 본문 내용(토큰 등)이 담길 수 있어 예외 메시지는 응답·로그에 넣지 않는다.
    @ExceptionHandler(HttpMessageNotReadableException.class)
    public ResponseEntity<ErrorResponse> handleHttpMessageNotReadableException(
        HttpMessageNotReadableException exception,
        HttpServletRequest request
    ) {
        ErrorResponse response = ErrorResponse.of(
            ErrorCode.INVALID_REQUEST,
            "요청 본문이 없거나 형식이 올바르지 않습니다.",
            request.getRequestURI()
        );

        return ResponseEntity
            .badRequest()
            .body(response);
    }

    // multipart 요청에 필수 파트(예: 사진 번역의 image)가 없으면 500 대신 400으로 응답한다.
    @ExceptionHandler(MissingServletRequestPartException.class)
    public ResponseEntity<ErrorResponse> handleMissingRequestPartException(
        MissingServletRequestPartException exception,
        HttpServletRequest request
    ) {
        ErrorResponse response = ErrorResponse.of(
            ErrorCode.INVALID_REQUEST,
            "필수 요청 파트가 없습니다: "
                + exception.getRequestPartName(),
            request.getRequestURI()
        );

        return ResponseEntity
            .badRequest()
            .body(response);
    }

    // 사진 번역의 request 파트가 JSON이 아니거나(HttpMediaTypeNotSupportedException) multipart 해석이 실패하면
    // (MultipartException) 400으로 응답한다. 다른 엔드포인트의 기존 처리(전역 500)는 바꾸지 않는다.
    // 응답과 로그에는 예외 메시지와 요청 본문을 넣지 않는다.
    @ExceptionHandler({HttpMediaTypeNotSupportedException.class, MultipartException.class})
    public ResponseEntity<ErrorResponse> handlePhotoTranslationMalformedRequest(
        Exception exception,
        HttpServletRequest request
    ) {
        if (!PHOTO_TRANSLATION_PATH.equals(request.getRequestURI())) {
            return handleUnexpectedException(exception, request);
        }

        log.debug("Malformed photo translation request: type={}", exception.getClass().getSimpleName());

        ErrorResponse response = ErrorResponse.of(
            ErrorCode.INVALID_REQUEST,
            "요청 형식이 올바르지 않습니다.",
            request.getRequestURI()
        );

        return ResponseEntity
            .badRequest()
            .body(response);
    }

    @ExceptionHandler(IllegalArgumentException.class)
    public ResponseEntity<ErrorResponse> handleIllegalArgumentException(
        IllegalArgumentException exception,
        HttpServletRequest request
    ) {
        ErrorResponse response = ErrorResponse.of(
            ErrorCode.INVALID_REQUEST,
            exception.getMessage(),
            request.getRequestURI()
        );

        return ResponseEntity
            .badRequest()
            .body(response);
    }

    @ExceptionHandler(NoResourceFoundException.class)
    public ResponseEntity<ErrorResponse> handleNoResourceFoundException(
        NoResourceFoundException exception,
        HttpServletRequest request
    ) {
        ErrorResponse response = ErrorResponse.of(
            ErrorCode.RESOURCE_NOT_FOUND,
            request.getRequestURI()
        );

        return ResponseEntity
            .status(ErrorCode.RESOURCE_NOT_FOUND.getStatus())
            .body(response);
    }

    @ExceptionHandler(MaxUploadSizeExceededException.class)
    public ResponseEntity<ErrorResponse>
        handleMaxUploadSizeExceededException(
            MaxUploadSizeExceededException exception,
            HttpServletRequest request
        ) {

        // 사진 번역은 계약대로 413으로 알린다. 프로필 이미지 업로드는 기존 응답(400)을 유지한다.
        if (PHOTO_TRANSLATION_PATH.equals(request.getRequestURI())) {
            ErrorResponse response = ErrorResponse.of(
                ErrorCode.PAYLOAD_TOO_LARGE,
                "사진은 5MB 이하만 보낼 수 있습니다.",
                request.getRequestURI()
            );

            return ResponseEntity
                .status(ErrorCode.PAYLOAD_TOO_LARGE.getStatus())
                .body(response);
        }

        String message =
            "프로필 이미지는 5MB 이하만 업로드할 수 있습니다.";

        ErrorResponse response = ErrorResponse.of(
            ErrorCode.INVALID_PROFILE_IMAGE,
            message,
            request.getRequestURI()
        );

        return ResponseEntity
            .badRequest()
            .body(response);
    }

    @ExceptionHandler(Exception.class)
    public ResponseEntity<ErrorResponse> handleUnexpectedException(
        Exception exception,
        HttpServletRequest request
    ) {
        log.error(
            "Unexpected exception: path={}",
            request.getRequestURI(),
            exception
        );

        ErrorResponse response = ErrorResponse.of(
            ErrorCode.INTERNAL_SERVER_ERROR,
            request.getRequestURI()
        );

        return ResponseEntity
            .status(ErrorCode.INTERNAL_SERVER_ERROR.getStatus())
            .body(response);
    }

    @ExceptionHandler(MethodArgumentTypeMismatchException.class)
    public ResponseEntity<ErrorResponse> handleTypeMismatchException(
        MethodArgumentTypeMismatchException exception,
        HttpServletRequest request
    ) {
        String message;

        if (
            exception.getRequiredType() != null
                && exception.getRequiredType().equals(LocalDate.class)
        ) {
            message = "날짜는 YYYY-MM-DD 형식이어야 합니다.";
        } else {
            message = "요청 파라미터 형식이 올바르지 않습니다.";
        }

        ErrorResponse response = ErrorResponse.of(
            ErrorCode.INVALID_REQUEST,
            message,
            request.getRequestURI()
        );

        return ResponseEntity
            .badRequest()
            .body(response);
    }

    @ExceptionHandler(HttpRequestMethodNotSupportedException.class)
    public ResponseEntity<ErrorResponse> handleHttpRequestMethodNotSupported(
        HttpRequestMethodNotSupportedException exception,
        HttpServletRequest request
    ) {
        ErrorResponse response = ErrorResponse.of(
            ErrorCode.METHOD_NOT_ALLOWED,
            request.getRequestURI()
        );

        return ResponseEntity
            .status(ErrorCode.METHOD_NOT_ALLOWED.getStatus())
            .body(response);
    }
}