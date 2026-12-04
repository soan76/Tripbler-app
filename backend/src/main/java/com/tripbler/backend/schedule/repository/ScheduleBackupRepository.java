package com.tripbler.backend.schedule.repository;

import java.util.Collection;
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

    // 목록용. 새 것부터, 원문 암호문·nonce를 빼고 목록에 필요한 열만 읽는다(ScheduleBackupListRow).
    @Query("""
        select new com.tripbler.backend.schedule.repository.ScheduleBackupListRow(
            b.publicId, b.createdAt, b.schemaVersion, b.itemCount, b.archivedCount, b.sizeBytes, b.deviceLabel,
            b.labelKeyVersion, b.labelNonce, b.labelCiphertext)
        from ScheduleBackup b
        where b.userId = :userId
        order by b.createdAt desc, b.id desc
        """)
    List<ScheduleBackupListRow> findListRowsByUserId(@Param("userId") Long userId);

    Optional<ScheduleBackup> findByUserIdAndPublicId(Long userId, UUID publicId);

    Optional<ScheduleBackup> findByUserIdAndRequestId(Long userId, UUID requestId);

    // 백업 하나 삭제. 엔티티(암호문 포함)를 읽지 않고 지우며, 지운 행 수를 돌려준다(0이면 없음·남의 것).
    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("delete from ScheduleBackup b where b.userId = :userId and b.publicId = :publicId")
    int deleteByUserIdAndPublicId(@Param("userId") Long userId, @Param("publicId") UUID publicId);

    // 여러 개 삭제의 대상 고르기. 내 기록 중 고른 id만 돌려주며, 엔티티(암호문 포함)를 읽지 않고 id만 읽는다.
    @Query("select b.publicId from ScheduleBackup b where b.userId = :userId and b.publicId in :publicIds")
    List<UUID> findPublicIdsByUserIdAndPublicIdIn(
        @Param("userId") Long userId,
        @Param("publicIds") Collection<UUID> publicIds
    );

    // 여러 개 삭제. 삭제 쿼리 자체에도 사용자 조건을 걸어 다른 사용자의 id가 들어와도 지우지 않는다.
    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("delete from ScheduleBackup b where b.userId = :userId and b.publicId in :publicIds")
    int deleteByUserIdAndPublicIdIn(@Param("userId") Long userId, @Param("publicIds") Collection<UUID> publicIds);

    // 동의 철회·탈퇴 때 그 사용자의 백업을 모두 지운다.
    @Modifying(flushAutomatically = true, clearAutomatically = true)
    @Query("delete from ScheduleBackup b where b.userId = :userId")
    int deleteAllByUserId(@Param("userId") Long userId);
}
