package com.tripbler.backend.schedule.dto;

import jakarta.validation.constraints.NotNull;

public record ScheduleBackupConsentRequest(
    @NotNull Integer consentVersion
) {
}
