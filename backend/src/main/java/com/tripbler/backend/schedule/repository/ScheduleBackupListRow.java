package com.tripbler.backend.schedule.repository;

import java.time.Instant;
import java.util.UUID;

// 목록 한 줄을 만들 열만 읽는 조회 결과(ScheduleBackupRepository.findListRowsByUserId).
// 원문 암호문(ciphertext)과 그 nonce는 넣지 않는다. 기록이 최대 50개라 원문까지 읽으면 요청마다 수십 MiB를 읽게 된다.
// 기록 이름 열 3개는 서비스가 복호화해 ScheduleBackupSummary.label로 바꾼다(이름이 없으면 셋 모두 null).
public record ScheduleBackupListRow(
    UUID publicId,
    Instant createdAt,
    int schemaVersion,
    int itemCount,
    int archivedCount,
    int sizeBytes,
    String deviceLabel,
    Integer labelKeyVersion,
    byte[] labelNonce,
    byte[] labelCiphertext
) {
}
