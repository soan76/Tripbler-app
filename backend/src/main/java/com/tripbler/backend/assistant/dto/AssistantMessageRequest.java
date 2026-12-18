package com.tripbler.backend.assistant.dto;

import java.math.BigDecimal;
import java.util.List;

import jakarta.validation.Valid;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/**
 * 집사 메시지 요청. 계약: docs/assistant-api/messages.md 2절.
 *
 * <p>입력 종류(text·choice·location)마다 필요한 필드가 달라 그 확인은 {@link #inputProblem()}이 한다.
 */
public record AssistantMessageRequest(
    @NotNull
    @Pattern(regexp = UUID_PATTERN)
    String requestId,

    @Pattern(regexp = SERVER_ID_PATTERN)
    String conversationId,

    @NotNull
    Integer actionsVersion,

    @NotNull
    @Valid
    Input input,

    @NotNull
    @Valid
    Context context,

    @Size(max = 5)
    List<@NotNull @Valid ActionResult> lastActionResults
) {

    public static final String UUID_PATTERN =
        "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$";

    /** 서버가 만든 ID(대화, 대기 작업, 선택지, 실행 지시, 결과 목록). 64자 이하. */
    public static final String SERVER_ID_PATTERN = "^[A-Za-z0-9_-]{1,64}$";

    public static final String PLACE_ID_PATTERN = "^[A-Za-z0-9_-]{1,300}$";

    public static final int TEXT_MAX_CODE_POINTS = 500;

    public enum InputType { text, choice, location }

    public record Input(
        @NotNull
        InputType type,

        @Size(max = 2000)
        String text,

        @Pattern(regexp = SERVER_ID_PATTERN)
        String pendingId,

        @Pattern(regexp = SERVER_ID_PATTERN)
        String choiceId,

        @DecimalMin("-90")
        @DecimalMax("90")
        BigDecimal latitude,

        @DecimalMin("-180")
        @DecimalMax("180")
        BigDecimal longitude
    ) {
        /** 앞뒤 공백을 지운 문장. text 입력이 아니면 null. */
        public String trimmedText() {
            return text == null ? null : text.strip();
        }
    }

    public record Context(
        @Pattern(regexp = "^[A-Za-z]{3}$")
        String preferredCurrency,

        @Size(max = 20)
        List<@NotNull @Pattern(regexp = "^[A-Za-z]{2}$") String> travelCountries,

        @Valid
        MapContext map
    ) {
    }

    public record MapContext(
        @Pattern(regexp = SERVER_ID_PATTERN)
        String resultSetId,

        @Size(max = 20)
        List<@NotNull @Pattern(regexp = PLACE_ID_PATTERN) String> placeIds,

        @Pattern(regexp = PLACE_ID_PATTERN)
        String selectedPlaceId
    ) {
    }

    public enum ActionStatus { succeeded, failed, cancelled, expired, rejected }

    public record ActionResult(
        @NotNull
        @Pattern(regexp = SERVER_ID_PATTERN)
        String actionId,

        @NotNull
        ActionStatus status,

        @Pattern(regexp = "^[A-Z_]{1,50}$")
        String errorCode
    ) {
    }

    /**
     * 입력 종류에 맞는 필드가 있는지 본다. 문제가 없으면 null, 있으면 400 안내 문구.
     * 좌표는 NaN·무한대가 올 수 없다(BigDecimal로 받음).
     */
    public String inputProblem() {
        return switch (input.type()) {
            case text -> {
                String trimmed = input.trimmedText();
                if (trimmed == null) {
                    yield "문장을 입력해 주세요.";
                }
                int length = trimmed.codePointCount(0, trimmed.length());
                yield length < 1 || length > TEXT_MAX_CODE_POINTS ? "문장은 1~500자여야 합니다." : null;
            }
            case choice -> conversationId == null || input.pendingId() == null || input.choiceId() == null
                ? "선택지 답에는 대화 ID, 질문 ID, 선택지 ID가 필요합니다."
                : null;
            case location -> conversationId == null || input.pendingId() == null
                || input.latitude() == null || input.longitude() == null
                ? "위치 답에는 대화 ID, 질문 ID, 위도, 경도가 필요합니다."
                : null;
        };
    }
}
