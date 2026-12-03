package com.tripbler.backend.schedule.dto;

public record ScheduleBackupDetailResponse(
    ScheduleBackupSummary backup,
    String payload
) {
}
