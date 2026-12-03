package com.tripbler.backend.schedule.entity;

import java.time.Instant;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.FetchType;
import jakarta.persistence.Id;
import jakarta.persistence.JoinColumn;
import jakarta.persistence.MapsId;
import jakarta.persistence.OneToOne;
import jakarta.persistence.Table;

import com.tripbler.backend.user.entity.User;

// 일정 서버 백업 전송 동의 기록. 동의 문구는 앱에 있고, 서버는 문구 버전과 시각만 둔다.
// 만들기 때 이 행에 잠금을 걸어 같은 계정의 동시 만들기를 줄 세운다.
@Entity
@Table(name = "schedule_backup_consents")
public class ScheduleBackupConsent {

    @Id
    @Column(name = "user_id")
    private Long userId;

    @MapsId
    @OneToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id")
    private User user;

    @Column(name = "consent_version", nullable = false)
    private int consentVersion;

    @Column(name = "consented_at", nullable = false)
    private Instant consentedAt;

    protected ScheduleBackupConsent() {
    }

    public ScheduleBackupConsent(User user, int consentVersion, Instant consentedAt) {
        this.user = user;
        this.consentVersion = consentVersion;
        this.consentedAt = consentedAt;
    }

    // 다시 동의하면(문구 버전이 바뀐 뒤) 버전과 시각을 새로 기록한다.
    public void renew(int consentVersion, Instant consentedAt) {
        this.consentVersion = consentVersion;
        this.consentedAt = consentedAt;
    }

    public Long getUserId() {
        return userId;
    }

    public int getConsentVersion() {
        return consentVersion;
    }

    public Instant getConsentedAt() {
        return consentedAt;
    }
}
