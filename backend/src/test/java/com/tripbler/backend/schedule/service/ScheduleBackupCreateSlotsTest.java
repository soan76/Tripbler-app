package com.tripbler.backend.schedule.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import org.junit.jupiter.api.Test;

import com.tripbler.backend.common.exception.TooManyRequestsException;

class ScheduleBackupCreateSlotsTest {

    @Test
    void 전체_자리가_다_차면_기다리지_않고_429_1초() {
        ScheduleBackupCreateSlots slots = new ScheduleBackupCreateSlots(2, 1);
        ScheduleBackupCreateSlots.Permit first = slots.acquire("a");
        ScheduleBackupCreateSlots.Permit second = slots.acquire("b");

        assertThatThrownBy(() -> slots.acquire("c"))
            .isInstanceOf(TooManyRequestsException.class)
            .extracting(e -> ((TooManyRequestsException) e).getRetryAfterSeconds())
            .isEqualTo(1L);
        // 전체 자리가 없어 거절하면 사용자 자리도 잡지 않는다.
        assertThat(slots.trackedUsers()).isEqualTo(2);

        first.close();
        second.close();
        assertThat(slots.available()).isEqualTo(2);
        assertThat(slots.trackedUsers()).isZero();
    }

    // N1: 계정 하나가 전체 자리를 모두 차지하지 못한다.
    @Test
    void 같은_사용자는_사용자별_상한까지만_잡고_전체_자리를_쓰지_않는다() {
        ScheduleBackupCreateSlots slots = new ScheduleBackupCreateSlots(4, 1);
        ScheduleBackupCreateSlots.Permit held = slots.acquire("a");

        assertThatThrownBy(() -> slots.acquire("a"))
            .isInstanceOf(TooManyRequestsException.class)
            .extracting(e -> ((TooManyRequestsException) e).getRetryAfterSeconds())
            .isEqualTo(1L);
        assertThat(slots.available()).isEqualTo(3);

        slots.acquire("b").close();
        held.close();
        slots.acquire("a").close();
        assertThat(slots.available()).isEqualTo(4);
        assertThat(slots.trackedUsers()).isZero();
    }

    @Test
    void 닫으면_자리를_돌려주고_두_번_닫아도_한_번만_돌려준다() {
        ScheduleBackupCreateSlots slots = new ScheduleBackupCreateSlots(1, 1);
        ScheduleBackupCreateSlots.Permit permit = slots.acquire("a");

        permit.close();
        permit.close();

        assertThat(slots.available()).isEqualTo(1);
        assertThat(slots.trackedUsers()).isZero();
        slots.acquire("a").close();
    }

    @Test
    void 설정값이_1보다_작으면_1자리() {
        ScheduleBackupCreateSlots slots = new ScheduleBackupCreateSlots(0, 0);
        assertThat(slots.capacity()).isEqualTo(1);
        assertThat(slots.perUserCapacity()).isEqualTo(1);
    }
}
