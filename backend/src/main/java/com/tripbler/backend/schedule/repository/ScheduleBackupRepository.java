package com.tripbler.backend.schedule.repository;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import com.tripbler.backend.schedule.entity.ScheduleBackup;

// 모든 조회·삭제는 사용자 id를 함께 건다(다른 사용자의 백업에 닿지 않게).
public interface ScheduleBackupRepository extends JpaRepository<ScheduleBackup, Long> {

    // 오래된 것부터
    List<ScheduleBackup> findAllByUserIdOrderByCreatedAtAscIdAsc(Long userId);

    // 개수만 센다(암호문을 읽지 않는다). 만들기의 한도 확인용.
    long countByUserId(Long userId);

    // 새 것부터
    List<ScheduleBackup> findAllByUserIdOrderByCreatedAtDescIdDesc(Long userId);

    Optional<ScheduleBackup> findByUserIdAndPublicId(Long userId, UUID publicId);

    Optional<ScheduleBackup> findByUserIdAndRequestId(Long userId, UUID requestId);

    // 백업 하나 삭제. 엔티티(암호문 포함)를 읽지 않고 지우며, 지운 행 수를 돌려준다(0이면 없음·남의 것).
    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("delete from ScheduleBackup b where b.userId = :userId and b.publicId = :publicId")
    int deleteByUserIdAndPublicId(@Param("userId") Long userId, @Param("publicId") UUID publicId);

    // 동의 철회·탈퇴 때 그 사용자의 백업을 모두 지운다.
    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("delete from ScheduleBackup b where b.userId = :userId")
    int deleteAllByUserId(@Param("userId") Long userId);
}
