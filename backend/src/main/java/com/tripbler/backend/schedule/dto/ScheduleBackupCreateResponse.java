package com.tripbler.backend.schedule.dto;

import java.util.UUID;

public record ScheduleBackupCreateResponse(
    ScheduleBackupSummary backup,
    UUID replacedBackupId
) {
}
