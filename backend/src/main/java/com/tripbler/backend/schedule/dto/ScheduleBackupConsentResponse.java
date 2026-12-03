package com.tripbler.backend.schedule.dto;

import java.time.Instant;

public record ScheduleBackupConsentResponse(
    boolean consented,
    Integer consentVersion,
    Instant consentedAt
) {

    public static ScheduleBackupConsentResponse none() {
        return new ScheduleBackupConsentResponse(false, null, null);
    }
}
