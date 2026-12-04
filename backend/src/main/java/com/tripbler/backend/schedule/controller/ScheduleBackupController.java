package com.tripbler.backend.schedule.controller;

import java.util.List;
import java.util.UUID;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;

import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.tripbler.backend.schedule.dto.ScheduleBackupBulkDeleteResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupConsentRequest;
import com.tripbler.backend.schedule.dto.ScheduleBackupConsentResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupCreateResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupDetailResponse;
import com.tripbler.backend.schedule.dto.ScheduleBackupListResponse;
import com.tripbler.backend.schedule.service.ScheduleBackupCreateSlots;
import com.tripbler.backend.schedule.service.ScheduleBackupService;

// 일정 서버 백업(로그인 필요, SecurityConfig). 계약: docs/schedule-backup-api.md
// 일정 내용이 담긴 응답이라 모두 Cache-Control: no-store를 붙인다.
@RestController
@RequestMapping("/api/v1/schedule-backups")
public class ScheduleBackupController {

    private final ScheduleBackupService scheduleBackupService;
    private final ScheduleBackupRequestReader requestReader;
    private final ScheduleBackupCreateSlots createSlots;

    public ScheduleBackupController(
        ScheduleBackupService scheduleBackupService,
        ScheduleBackupRequestReader requestReader,
        ScheduleBackupCreateSlots createSlots
    ) {
        this.scheduleBackupService = scheduleBackupService;
        this.requestReader = requestReader;
        this.createSlots = createSlots;
    }

    @GetMapping("/consent")
    public ResponseEntity<ScheduleBackupConsentResponse> getConsent(@AuthenticationPrincipal Jwt jwt) {
        return noStore(HttpStatus.OK, scheduleBackupService.getConsent(jwt.getSubject()));
    }

    @PutMapping("/consent")
    public ResponseEntity<ScheduleBackupConsentResponse> giveConsent(
        @AuthenticationPrincipal Jwt jwt,
        @Valid @RequestBody ScheduleBackupConsentRequest request
    ) {
        return noStore(
            HttpStatus.OK,
            scheduleBackupService.giveConsent(jwt.getSubject(), request.consentVersion())
        );
    }

    @DeleteMapping("/consent")
    public ResponseEntity<Void> withdrawConsent(@AuthenticationPrincipal Jwt jwt) {
        scheduleBackupService.withdrawConsent(jwt.getSubject());
        return ResponseEntity.noContent().build();
    }

    @GetMapping
    public ResponseEntity<ScheduleBackupListResponse> list(@AuthenticationPrincipal Jwt jwt) {
        return noStore(HttpStatus.OK, scheduleBackupService.list(jwt.getSubject()));
    }

    // 본문 길이 헤더(없으면 411, 자리·한도를 쓰지 않음) → 동시 처리 자리(사용자별 → 서버 전체) → 사용자 한도 → 본문 순서로
    // 확인한다(자리가 없어 거절하면 사용자 한도를 쓰지 않음).
    // 자리는 본문 읽기부터 저장까지 잡고 있다가 성공·실패 모두 돌려준다. 본문 읽기에는 시간 상한이 있다(RequestReader).
    // 새로 만들면 201, 같은 requestId로 이미 만들었으면 200.
    @PostMapping
    public ResponseEntity<ScheduleBackupCreateResponse> create(
        @AuthenticationPrincipal Jwt jwt,
        HttpServletRequest request
    ) {
        String subject = jwt.getSubject();
        requestReader.requireDeclaredLength(request);
        try (ScheduleBackupCreateSlots.Permit ignored = createSlots.acquire(subject)) {
            scheduleBackupService.acquireCreateLimit(subject);
            ScheduleBackupService.CreateResult result =
                scheduleBackupService.create(subject, requestReader.read(request));
            return noStore(result.created() ? HttpStatus.CREATED : HttpStatus.OK, result.response());
        }
    }

    @GetMapping("/{backupId}")
    public ResponseEntity<ScheduleBackupDetailResponse> get(
        @AuthenticationPrincipal Jwt jwt,
        @PathVariable String backupId
    ) {
        return noStore(HttpStatus.OK, scheduleBackupService.get(jwt.getSubject(), backupId));
    }

    @DeleteMapping("/{backupId}")
    public ResponseEntity<Void> delete(
        @AuthenticationPrincipal Jwt jwt,
        @PathVariable String backupId
    ) {
        scheduleBackupService.delete(jwt.getSubject(), backupId);
        return ResponseEntity.noContent().build();
    }

    // 여러 개 삭제. 본문 {"backupIds":[...]}(1~50개 UUID, 중복 없음). 지운 내 기록 id만 돌려준다(없으면 빈 목록, 200).
    @PostMapping("/delete")
    public ResponseEntity<ScheduleBackupBulkDeleteResponse> deleteMany(
        @AuthenticationPrincipal Jwt jwt,
        HttpServletRequest request
    ) {
        List<UUID> backupIds = requestReader.readBackupIds(request);
        return noStore(
            HttpStatus.OK,
            ScheduleBackupBulkDeleteResponse.of(scheduleBackupService.deleteMany(jwt.getSubject(), backupIds))
        );
    }

    private static <T> ResponseEntity<T> noStore(HttpStatus status, T body) {
        return ResponseEntity.status(status).cacheControl(CacheControl.noStore()).body(body);
    }
}
