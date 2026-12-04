package com.tripbler.backend.schedule.dto;

import java.util.List;
import java.util.UUID;

// 여러 개 삭제 응답: 실제로 지운 내 기록 id만(요청 순서). 없는 id·다른 사용자 id는 넣지 않는다.
public record ScheduleBackupBulkDeleteResponse(List<String> deletedIds) {

    public static ScheduleBackupBulkDeleteResponse of(List<UUID> deleted) {
        return new ScheduleBackupBulkDeleteResponse(deleted.stream().map(UUID::toString).toList());
    }
}
