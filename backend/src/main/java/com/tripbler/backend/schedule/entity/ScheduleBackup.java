package com.tripbler.backend.schedule.entity;

import java.time.Instant;
import java.util.UUID;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.FetchType;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Index;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.ManyToOne;
import jakarta.persistence.Table;
import jakarta.persistence.UniqueConstraint;

import com.tripbler.backend.user.entity.User;

// 일정 서버 백업 하나. 일정 원문은 암호문(ciphertext)으로만 둔다. 평문 열은 개수·크기·시각·형식 버전·기기 종류뿐이다.
// 계약: docs/schedule-backup-api.md 4절.
@Entity
@Table(
    name = "schedule_backups",
    uniqueConstraints = @UniqueConstraint(
        name = "uk_schedule_backups_user_request",
        columnNames = {"user_id", "request_id"}
    ),
    indexes = @Index(
        name = "idx_schedule_backups_user_created",
        columnList = "user_id, created_at"
    )
)
public class ScheduleBackup {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    // API의 backupId. 순번 id를 드러내지 않는다.
    @Column(name = "public_id", nullable = false, unique = true, updatable = false)
    private UUID publicId;

    // FK(users.id)를 만들려고 관계로 둔다. 조회 조건에는 아래 userId를 쓴다.
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false, updatable = false)
    private User user;

    @Column(name = "user_id", insertable = false, updatable = false)
    private Long userId;

    // 앱이 만든 요청 번호. 같은 계정에서 같은 번호로 다시 보내면 새로 만들지 않는다.
    @Column(name = "request_id", nullable = false, updatable = false)
    private UUID requestId;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    @Column(name = "schema_version", nullable = false)
    private int schemaVersion;

    @Column(name = "item_count", nullable = false)
    private int itemCount;

    @Column(name = "archived_count", nullable = false)
    private int archivedCount;

    // 평문 UTF-8 크기
    @Column(name = "size_bytes", nullable = false)
    private int sizeBytes;

    @Column(name = "device_label", length = 30)
    private String deviceLabel;

    // 암호화에 쓴 키 번호. 키를 바꿔도 예전 백업을 예전 키로 읽는다.
    @Column(name = "key_version", nullable = false)
    private int keyVersion;

    @Column(name = "nonce", nullable = false)
    private byte[] nonce;

    @Column(name = "ciphertext", nullable = false)
    private byte[] ciphertext;

    protected ScheduleBackup() {
    }

    public ScheduleBackup(
        UUID publicId,
        User user,
        UUID requestId,
        Instant createdAt,
        int schemaVersion,
        int itemCount,
        int archivedCount,
        int sizeBytes,
        String deviceLabel,
        int keyVersion,
        byte[] nonce,
        byte[] ciphertext
    ) {
        this.publicId = publicId;
        this.user = user;
        this.userId = user.getId();
        this.requestId = requestId;
        this.createdAt = createdAt;
        this.schemaVersion = schemaVersion;
        this.itemCount = itemCount;
        this.archivedCount = archivedCount;
        this.sizeBytes = sizeBytes;
        this.deviceLabel = deviceLabel;
        this.keyVersion = keyVersion;
        this.nonce = nonce;
        this.ciphertext = ciphertext;
    }

    public Long getId() {
        return id;
    }

    public UUID getPublicId() {
        return publicId;
    }

    public Long getUserId() {
        return userId;
    }

    public UUID getRequestId() {
        return requestId;
    }

    public Instant getCreatedAt() {
        return createdAt;
    }

    public int getSchemaVersion() {
        return schemaVersion;
    }

    public int getItemCount() {
        return itemCount;
    }

    public int getArchivedCount() {
        return archivedCount;
    }

    public int getSizeBytes() {
        return sizeBytes;
    }

    public String getDeviceLabel() {
        return deviceLabel;
    }

    public int getKeyVersion() {
        return keyVersion;
    }

    public byte[] getNonce() {
        return nonce;
    }

    public byte[] getCiphertext() {
        return ciphertext;
    }
}
