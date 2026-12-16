# 일정 여행 그룹 서버 v4 계획

> **상태: 보류.** 서버를 배포할 때 시작한다. 앱의 여행 그룹은 이 작업 없이 [앱 계획](2026-12-06-schedule-trips.md)대로 먼저 만든다(기기 v4, 서버 v3, 사용자 결정 2026-12-16).

**Goal:** 서버 기록에 여행 정보(`trip`)를 함께 담아, 다른 기기나 재설치 뒤에도 제목을 다시 묻지 않고 원래 여행으로 되살린다.

**Spec:** `docs/mockups/schedule/trips.md`의 "저장 형식 v4" 중 서버 원문.

## 결정할 것

- 여행 제목 길이: 서버는 grapheme을 세지 않고 코드 포인트 상한(예: 400)만 둔다. 50글자 규칙은 앱이 지킨다. 기록 이름(`label`) 60 코드 포인트는 그대로다.
- 일괄 생성 API(B2)를 넣을지. 넣으면 앱의 "서버 저장은 한 번에 5개까지" 제한을 없앨 수 있다.

## 서버 작업 (`backend/`, Claude를 `backend/`에서 실행)

### B1: 일정 백업 원문 v4 허용·검증

**Files:** `schedule/service/ScheduleBackupPolicy.java`, `schedule/service/SchedulePayloadInspector.java`, 해당 테스트, `docs/schedule-backup-api.md`

- [ ] `MAX_SCHEMA_VERSION` 3 → 4. 여행 제목 상한 상수 추가(예: `MAX_TRIP_TITLE_CODE_POINTS = 400`).
- [ ] Inspector: `version == 4`이면
  - `trip` 객체 필수: `id`(UUID 형식 문자열), `title`·`baseTitle`(비어 있지 않은 문자열, 상한 이하), `createdAt`(ISO 문자열).
  - `items` 배열 필수, 각 항목의 `tripId`가 있으면 `trip.id`와 같아야 함(없으면 거부할지 결정: 앱은 항상 넣으므로 **필수**로 한다).
  - `trashed`·`archived`가 있으면 거부(서버 원문에는 휴지통이 없다). `archivedCount`는 0.
  - 항목 수 `MAX_ENTRIES`, 원문 크기 `MAX_PAYLOAD_BYTES` 검사는 기존 그대로.
- [ ] v1~v3 검사 경로는 바꾸지 않는다.
- [ ] 테스트(`SchedulePayloadInspectorTest`, 서비스·컨트롤러 테스트): v4 정상, `trip` 없음, `id` 형식 오류, 빈 제목, 제목 상한 초과, `tripId` 불일치, `trashed` 포함, 버전 5 거부, v3 정상 유지.
- [ ] 문서 `docs/schedule-backup-api.md`: 원문 v4 형식, 검증 오류 코드, 앱 적용 순서(서버 먼저 배포).
- [ ] `./gradlew test --tests "*Schedule*"` → 영향이 넓으면 `./gradlew test`(DB 필요, 사용자 실행).

### B2: 일괄 생성 API (사용자 승인 시)

**Files:** `ScheduleBackupController`, `ScheduleBackupService`, `ScheduleBackupCreateSlots`, 새 DTO `ScheduleBackupBatchCreateRequest/Response`, `RateLimitBucket`(필요 시), 테스트, 문서

- [ ] `POST /api/v1/schedule-backups/batch`: `{entries:[{requestId, label, payload}]}`, 최대 개수(예: 50). 기존 단건 생성과 같은 동의·암호화·`requestId` 멱등 처리.
- [ ] 전체 한 트랜잭션: 남은 칸(`MAX_BACKUPS - 현재`)이 모자라면 409 `SCHEDULE_BACKUP_LIMIT_REACHED`로 하나도 만들지 않음. 하나라도 검증 실패면 400으로 전부 거부.
- [ ] 생성 한도는 요청 1회로 센다(분 5·일 30). 요청 본문 상한은 기존 `MAX_REQUEST_BODY_BYTES` 기준으로 정하고(여러 원문) 문서화.
- [ ] 응답: 항목별 `backupId`, `savedAt`, `requestId`(기존에 있던 것 포함).
- [ ] 테스트: 성공, 칸 부족 409, 한 항목 검증 실패 400, 같은 `requestId` 재요청, 동의 없음 403, 인증 없음 401, 빈 목록 400.
- [ ] `SecurityConfig` 변경 없음 확인(인증 필요 경로).

### B3: 점검

- [ ] `code-inspector`(sonnet) + `security-reviewer`(입력 검증·업로드 성격의 변경). 보고는 사용자에게 알리고 수정은 요청 시.
- [ ] `progress.md`·`progress/2026-12.md` 갱신.

## 앱 작업 (서버 배포 뒤)

- [ ] `serverFormatVersion` 3 → 4, 서버 원문 `{version:4, trip:{id,title,baseTitle,createdAt}, items}`(각 항목에 `tripId`). 기기 저장 형식은 바꾸지 않는다.
- [ ] 되살리기: v4 원문이면 `trip`을 쓰고, v1~v3 기록은 지금처럼 `serverLinks`나 제목 입력을 쓴다.
- [ ] B2를 넣었으면 여러 여행 저장을 한 요청으로 바꾸고 5개 제한을 없앤다.
- [ ] 예전 앱은 v4 기록을 "새 버전 형식"으로 보이고 되살리지 못한다는 점을 출시 안내에 적는다.

## 순서

B1 → B2(승인 시) → B3 점검 → 서버 배포 → 앱 작업 → 앱 배포. 서버보다 앱이 먼저 나가면 서버 저장이 400이 된다.
