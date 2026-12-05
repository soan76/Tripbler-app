package com.tripbler.backend.schedule.service;

// 일정 서버 백업 한도(사용자 결정 2026-12-03, docs/schedule-backup-api.md).
public final class ScheduleBackupPolicy {

    // 계정마다 보관하는 백업 수. 가득 차면 새로 만들 수 없고(409) 사용자가 지워야 한다(2026-12-05 변경, 예전 3개 교체).
    public static final int MAX_BACKUPS = 50;

    // 일정 원문(payload)의 UTF-8 크기 한도.
    public static final int MAX_PAYLOAD_BYTES = 512 * 1024;

    // 요청 본문 전체 한도. payload가 JSON 문자열로 한 번 더 감싸져 따옴표 등이 이스케이프되므로 넉넉히 둔다.
    public static final int MAX_REQUEST_BODY_BYTES = 1024 * 1024;

    // 여러 개 삭제 요청 본문 한도. UUID 50개(약 2 KiB)에 공백·줄바꿈을 넉넉히 더한 값이다.
    public static final int MAX_DELETE_BODY_BYTES = 16 * 1024;

    // 타임라인 일정 + 보관함 일정 개수 한도.
    public static final int MAX_ENTRIES = 1000;

    // 서버가 받는 가장 높은 일정 저장값 형식 버전(앱 SchedulePayload.formatVersion). 앱이 올리면 함께 올린다.
    public static final int MAX_SCHEMA_VERSION = 3;

    // 기록 이름(label) 최대 길이. UTF-16 길이가 아니라 코드 포인트로 센다(이모지 하나도 1자).
    public static final int MAX_LABEL_CODE_POINTS = 60;

    // 앱의 동의 문구 버전. 문구를 바꾸면 올리고, 예전 버전 동의는 동의 없음으로 본다.
    public static final int CURRENT_CONSENT_VERSION = 1;

    private ScheduleBackupPolicy() {
    }
}
