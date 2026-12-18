package com.tripbler.backend.common.ratelimit;

import java.time.Duration;

// 요청 제한 묶음. 같은 키라도 묶음이 다르면 따로 센다.
// 한도는 "최근 window 동안 maxRequests번"이고, minInterval이 있으면
// 마지막 요청 뒤 그 시간이 지나야 다시 허용한다.
public enum RateLimitBucket {

    LOGIN_IP(10, Duration.ofMinutes(1), Duration.ZERO),
    SEND_CODE_IP(5, Duration.ofMinutes(10), Duration.ZERO),
    SEND_CODE_EMAIL(5, Duration.ofMinutes(60), Duration.ofSeconds(60)),
    RECOVERY_SIGNUP_IP(30, Duration.ofMinutes(1), Duration.ZERO),
    SESSION_IP(60, Duration.ofMinutes(1), Duration.ZERO),

    // 장소 API(유료 Google 호출) 사용자별 제한. 키는 JWT sub. 숫자는 개발 초기 설정값이다.
    // 하루 한도가 전역 1시간 한도보다 작아 계정 하나로는 전역 한도를 채울 수 없다.
    // 지금 값에서는 하루 한도가 1시간 한도보다 작아 1시간 한도는 실제로 거절하지 않는다.
    PLACE_SEARCH_USER_MINUTE(10, Duration.ofMinutes(1), Duration.ZERO),
    PLACE_SEARCH_USER_HOUR(100, Duration.ofMinutes(60), Duration.ZERO),
    PLACE_SEARCH_USER_DAY(50, Duration.ofHours(24), Duration.ZERO),
    PLACE_DETAILS_USER_MINUTE(20, Duration.ofMinutes(1), Duration.ZERO),
    PLACE_DETAILS_USER_HOUR(200, Duration.ofMinutes(60), Duration.ZERO),
    PLACE_DETAILS_USER_DAY(100, Duration.ofHours(24), Duration.ZERO),

    // 장소 API 서버 전체 상한(모든 사용자 합산). 키는 고정값 하나라 키 상한과 무관하다.
    // 계정을 여러 개 만들어 사용자별 제한을 피해도 Google 호출 비용이 이 값을 넘지 않게 한다. 초기 설정값이다.
    // 1시간 한도는 몰아치기 공격을 1시간 단위로 끊을 뿐이다. 모두가 함께 쓰는 한도라
    // 계정 여러 개(1시간은 3개, 하루는 20개)로 모든 사용자를 막을 수 있고, 하루 한도를 매일 다시
    // 채우면 계속 막힌다. 근본 대책(가입 인증, IP별 한도)은 docs/places-api.md의 남은 과제다.
    // 이 묶음이 거절 상태로 바뀔 때 AuthRateLimiter가 WARN을 남긴다(포화 중 빈자리마다 다시 남을 수 있음).
    PLACE_SEARCH_GLOBAL_HOUR(125, Duration.ofMinutes(60), Duration.ZERO, true),
    PLACE_SEARCH_GLOBAL_DAY(1000, Duration.ofHours(24), Duration.ZERO, true),
    PLACE_DETAILS_GLOBAL_HOUR(250, Duration.ofMinutes(60), Duration.ZERO, true),
    PLACE_DETAILS_GLOBAL_DAY(2000, Duration.ofHours(24), Duration.ZERO, true),

    // 시간대 조회(서버 안의 경계 데이터로 계산, 외부 호출·비용 없음). 키는 JWT sub와 서버 전체.
    // 앱은 장소를 고를 때 한 번만 부른다. 요청마다 수 ms의 CPU를 쓰므로 반복 호출만 막는다. 초기 설정값이다.
    PLACE_TIMEZONE_USER_MINUTE(20, Duration.ofMinutes(1), Duration.ZERO),
    PLACE_TIMEZONE_USER_DAY(200, Duration.ofHours(24), Duration.ZERO),
    PLACE_TIMEZONE_GLOBAL_HOUR(2000, Duration.ofMinutes(60), Duration.ZERO, true),
    PLACE_TIMEZONE_GLOBAL_DAY(20000, Duration.ofHours(24), Duration.ZERO, true),

    // 번역 찍기 모드의 줄별 번역(유료 AI 호출). 키는 JWT sub와 서버 전체. 한 번 찍을 때 1회이고,
    // 언어를 바꾸면 다시 부른다. 숫자는 개발 초기 설정값이다.
    TRANSLATION_LINES_USER_MINUTE(10, Duration.ofMinutes(1), Duration.ZERO),
    TRANSLATION_LINES_USER_DAY(100, Duration.ofHours(24), Duration.ZERO),
    // 같은 IP(접속 주소)에서의 합산 한도. 가입 메일 인증이 없어 계정을 여러 개 만들어 사용자별 한도를 피하고
    // 서버 전체 한도를 채워 모두를 막는 것을 늦춘다. 하루 한도 300은 계정 3개분이다. 공용 와이파이·통신사
    // NAT 뒤의 여러 사람이 한 IP를 쓸 수 있어 사용자 한도보다 넉넉히 둔다. 서버 전체 하루 한도(2000)를
    // 채우려면 IP가 7개 이상 필요하다. 근본 대책(가입 인증)은 docs/translation-lines-api.md의 남은 일이다.
    TRANSLATION_LINES_IP_MINUTE(20, Duration.ofMinutes(1), Duration.ZERO),
    TRANSLATION_LINES_IP_DAY(300, Duration.ofHours(24), Duration.ZERO),
    TRANSLATION_LINES_GLOBAL_HOUR(300, Duration.ofMinutes(60), Duration.ZERO, true),
    TRANSLATION_LINES_GLOBAL_DAY(2000, Duration.ofHours(24), Duration.ZERO, true),

    // 사진 번역(유료 AI 호출). /lines와 같은 값이다.
    // 임시값: 실제 측정 뒤 확정
    TRANSLATION_PHOTO_USER_MINUTE(10, Duration.ofMinutes(1), Duration.ZERO),
    TRANSLATION_PHOTO_USER_DAY(100, Duration.ofHours(24), Duration.ZERO),
    TRANSLATION_PHOTO_IP_MINUTE(20, Duration.ofMinutes(1), Duration.ZERO),
    TRANSLATION_PHOTO_IP_DAY(300, Duration.ofHours(24), Duration.ZERO),
    TRANSLATION_PHOTO_GLOBAL_HOUR(300, Duration.ofMinutes(60), Duration.ZERO, true),
    TRANSLATION_PHOTO_GLOBAL_DAY(2000, Duration.ofHours(24), Duration.ZERO, true),

    // 글 번역의 AI 모델 호출(유료). 입력을 멈출 때마다 부르므로 찍기 모드보다 넉넉히 둔다. 개발 초기 설정값이다.
    TRANSLATION_TEXT_AI_USER_MINUTE(20, Duration.ofMinutes(1), Duration.ZERO),
    TRANSLATION_TEXT_AI_USER_DAY(300, Duration.ofHours(24), Duration.ZERO),
    TRANSLATION_TEXT_AI_IP_MINUTE(40, Duration.ofMinutes(1), Duration.ZERO),
    TRANSLATION_TEXT_AI_IP_DAY(900, Duration.ofHours(24), Duration.ZERO),
    TRANSLATION_TEXT_AI_GLOBAL_HOUR(600, Duration.ofMinutes(60), Duration.ZERO, true),
    TRANSLATION_TEXT_AI_GLOBAL_DAY(4000, Duration.ofHours(24), Duration.ZERO, true),

    // 글 번역의 Google 호출(유료). 로그인 없이 부를 수 있어 IP와 서버 전체로만 센다. 개발 초기 설정값이다.
    // 로그인하지 않은 사진 번역은 문단마다 한 번(최대 50번) 부르고 하나라도 거절되면 사진 전체가 실패하므로,
    // 1분 한도를 사진 3장분으로 둔다. IP 하루 한도는 서버 전체 1시간 한도보다 작아 IP 하나로 모두를 막지 못한다.
    TRANSLATION_TEXT_GOOGLE_IP_MINUTE(150, Duration.ofMinutes(1), Duration.ZERO),
    TRANSLATION_TEXT_GOOGLE_IP_DAY(600, Duration.ofHours(24), Duration.ZERO),
    TRANSLATION_TEXT_GOOGLE_GLOBAL_HOUR(1500, Duration.ofMinutes(60), Duration.ZERO, true),
    TRANSLATION_TEXT_GOOGLE_GLOBAL_DAY(4000, Duration.ofHours(24), Duration.ZERO, true),

    // 일정 서버 백업(외부 호출 없음, DB·암호화). 키는 JWT sub. 계정당 보관은 3개라 저장 용량은 늘지 않고,
    // 반복 쓰기·읽기만 막는다. 계약: docs/schedule-backup-api.md 3절.
    SCHEDULE_BACKUP_CREATE_USER_MINUTE(5, Duration.ofMinutes(1), Duration.ZERO),
    SCHEDULE_BACKUP_CREATE_USER_DAY(30, Duration.ofHours(24), Duration.ZERO),
    SCHEDULE_BACKUP_READ_USER_MINUTE(60, Duration.ofMinutes(1), Duration.ZERO),
    SCHEDULE_BACKUP_WRITE_USER_MINUTE(20, Duration.ofMinutes(1), Duration.ZERO),

    // AI 집사(유료 LLM 호출). 키는 JWT sub와 서버 전체. 1분 한도는 메시지 요청 전부, 하루 한도는 문장 입력만 센다
    // (선택지·위치 답은 한 번만 쓰는 pendingId가 필요해 따로 세지 않는다). 계약: docs/assistant-api/limits-and-errors.md
    // 서버 전체 하루 한도는 개발·시험용 시작값이며 실제 토큰 사용량을 잰 뒤 공개 전에 다시 정한다.
    ASSISTANT_USER_MINUTE(10, Duration.ofMinutes(1), Duration.ZERO),
    ASSISTANT_TEXT_USER_DAY(50, Duration.ofHours(24), Duration.ZERO),
    ASSISTANT_TEXT_GLOBAL_DAY(1000, Duration.ofHours(24), Duration.ZERO, true);

    private final int maxRequests;
    private final Duration window;
    private final Duration minInterval;
    private final boolean warnOnLimit;

    RateLimitBucket(
        int maxRequests,
        Duration window,
        Duration minInterval
    ) {
        this(maxRequests, window, minInterval, false);
    }

    RateLimitBucket(
        int maxRequests,
        Duration window,
        Duration minInterval,
        boolean warnOnLimit
    ) {
        this.maxRequests = maxRequests;
        this.window = window;
        this.minInterval = minInterval;
        this.warnOnLimit = warnOnLimit;
    }

    public int maxRequests() {
        return maxRequests;
    }

    public Duration window() {
        return window;
    }

    public Duration minInterval() {
        return minInterval;
    }

    // 서버 전체 한도처럼 거절되기 시작하면 운영자가 알아야 하는 묶음인지.
    boolean warnOnLimit() {
        return warnOnLimit;
    }

    // 마지막 기록 뒤 이 시간이 지나면 키의 기록이 모두 의미를 잃는다.
    Duration retention() {
        return window.compareTo(minInterval) >= 0 ? window : minInterval;
    }
}
