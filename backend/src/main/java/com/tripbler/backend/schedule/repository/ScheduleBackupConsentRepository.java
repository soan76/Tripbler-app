package com.tripbler.backend.schedule.repository;

import java.util.Optional;

import jakarta.persistence.LockModeType;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import com.tripbler.backend.schedule.entity.ScheduleBackupConsent;

public interface ScheduleBackupConsentRepository
    extends JpaRepository<ScheduleBackupConsent, Long> {

    // 만들기·동의 철회 때 같은 계정의 요청을 줄 세운다(SELECT … FOR UPDATE).
    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select c from ScheduleBackupConsent c where c.userId = :userId")
    Optional<ScheduleBackupConsent> findForUpdate(@Param("userId") Long userId);

    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("delete from ScheduleBackupConsent c where c.userId = :userId")
    int deleteAllByUserId(@Param("userId") Long userId);
}
