package com.tripbler.backend.schedule.dto;

import java.time.Instant;
import java.util.UUID;

import com.tripbler.backend.schedule.entity.ScheduleBackup;

// 백업 목록 항목. 원문은 넣지 않는다. label은 복호화한 기록 이름(없거나 복호화하지 못하면 null).
public record ScheduleBackupSummary(
    UUID backupId,
    Instant createdAt,
    int schemaVersion,
    int itemCount,
    int archivedCount,
    int sizeBytes,
    String deviceLabel,
    String label
) {

    public static ScheduleBackupSummary from(ScheduleBackup backup, String label) {
        return new ScheduleBackupSummary(
            backup.getPublicId(),
            backup.getCreatedAt(),
            backup.getSchemaVersion(),
            backup.getItemCount(),
            backup.getArchivedCount(),
            backup.getSizeBytes(),
            backup.getDeviceLabel(),
            label
        );
    }
}
