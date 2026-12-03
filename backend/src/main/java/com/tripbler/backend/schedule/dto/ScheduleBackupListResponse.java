package com.tripbler.backend.schedule.dto;

import java.util.List;

public record ScheduleBackupListResponse(
    int maxBackups,
    int maxPayloadBytes,
    List<ScheduleBackupSummary> backups
) {
}
