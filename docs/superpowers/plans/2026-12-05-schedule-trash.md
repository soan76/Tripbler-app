# 일정 휴지통·서버 기록 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 보관함 기능을 없애고, 일정 삭제를 30일 휴지통(기기)으로 보내며, 사용자가 고를 때만 서버에 "기록"(최대 50개, 이름 암호화)으로 저장한다.

**Architecture:** 휴지통은 `ScheduleData.trashed`로 일정 저장값 안에 두어(형식 v3) 지우기를 한 번의 저장으로 끝낸다. 서버 기록은 기존 서버 백업 API를 그대로 쓰되 백엔드 한도를 50·교체 없음(409)으로 바꾸고 암호화한 `label`을 더한다. 화면은 지금 `ScheduleBackupScreen`을 "보관함"(`휴지통 | 서버 저장`)으로 바꾼다.

**Tech Stack:** Flutter·Riverpod 3(`flutter_riverpod`), shared_preferences / Spring Boot 4.1·Java 17·JPA·PostgreSQL, AES-256-GCM.

**Spec:** `docs/superpowers/specs/2026-12-05-schedule-trash-design.md` (실행자는 이 계획과 함께 읽는다)

## Global Constraints

- 휴지통 보관 기간: 지운 시각부터 **30일**(`now - trashedAt >= 30일`이면 정리). 기기 시각 기준.
- 서버 기록 한도: 계정당 **50개**, 가득 차면 교체하지 않고 409 `SCHEDULE_BACKUP_LIMIT_REACHED`.
- 앱 저장 형식: `{"version": 3, "items": [...], "trashed": [{...일정 필드, "trashedAt": ISO}]}`. 서버로 보내는 원문은 늘 `{"version": 3, "items": [...]}`(휴지통 없음).
- 서버 `MAX_SCHEMA_VERSION` = 3. 기록 이름 `label` 1~60자, 서버가 payload와 같은 키로 따로 암호화.
- 화면 문구(설계 그대로): 화면 제목 "보관함", 탭 "휴지통" / "서버 저장", 확인창 칸 "서버에 저장하기"(기본 꺼짐), 로그아웃 시 "로그인하면 서버에 저장할 수 있어요", 가득 참 "서버 저장이 50개로 가득 찼어요. 오래된 기록을 지워 주세요", 이름 없는 기록 "기록".
- 프로젝트 규칙: 코드 파일 450줄 이하(`AGENTS.md`), Dart 변경 파일마다 `dart format` + `flutter analyze --no-pub <경로>`, 테스트는 `flutter test --no-pub <경로>`. 백엔드는 `backend/`에서 `./gradlew test --tests ...`.
- 커밋 메시지 끝: 빈 줄 + `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- 로그에 일정 원문·제목·기록 이름을 남기지 않는다.

## Review Focus

1. **30일 경계와 시계**: 정확히 30일째·기기 시각을 과거로 돌린 경우(`trashedAt`이 미래) — 30일 지난 것만 지우고 미래 시각 항목은 지우지 않는다. → Task 3 테스트.
2. **서버 저장 실패**: "서버에 저장하기"를 켜고 409·오프라인·403이 나면 일정이 하나도 휴지통으로 가지 않는다. → Task 6 테스트.
3. **v2 저장값 이전**: 보관함 일정이 있는 v2 저장값(타임라인과 같은 id 포함)을 읽으면 잃는 일정 없이 타임라인에 들어가고 자동 백업이 생기지 않는다. → Task 2 테스트.
4. **휴지통과 같은 id 되살리기**: 서버 기록에서 휴지통에 있는 일정을 되살리면 새 id로 들어가 휴지통 항목과 id가 겹치지 않는다. → Task 4 테스트.
5. **50개 목록 열기**: 서버 탭을 열 때 원문을 하나도 내려받지 않는다(호출 한도 1분 60회). → Task 5 테스트.

---

### Task 0: 작업 브랜치

- [ ] `tripbler/`에서 `git switch -c feature/schedule-trash main` (실행 전에 사용자에게 기준 브랜치를 확인한다: 지금 브랜치 `feature/duty-free-rules-api`는 아직 main에 합쳐지지 않았다).

### Task 1: 백엔드 — 50개 한도·409·형식 v3

**Files:**
- Modify: `backend/src/main/java/com/tripbler/backend/schedule/service/ScheduleBackupPolicy.java` (`MAX_BACKUPS = 50`, `MAX_SCHEMA_VERSION = 3`, 주석)
- Modify: `backend/src/main/java/com/tripbler/backend/schedule/service/ScheduleBackupService.java:176-186` (교체 루프 → 개수 확인)
- Modify: `backend/src/main/java/com/tripbler/backend/common/exception/ErrorCode.java` (`SCHEDULE_BACKUP_LIMIT_REACHED`, 409, 메시지 "서버 저장 개수 한도에 도달했습니다.")
- Test: `backend/src/test/java/com/tripbler/backend/schedule/service/ScheduleBackupServiceTest.java`, `.../controller/ScheduleBackupControllerTest.java`, `.../service/SchedulePayloadInspectorTest.java`
- Docs: `backend/docs/schedule-backup-api.md` 1-2·1-3·2·3·4-1·8절

**Interfaces:**
- Produces: 만들기 응답 409 `{"code": "SCHEDULE_BACKUP_LIMIT_REACHED"}`. `replacedBackupId`는 늘 null(필드 유지). 목록 `maxBackups: 50`.

- [ ] **Step 1: 실패 테스트**
  - `ScheduleBackupServiceTest.create_throwsLimitReached_whenFiftyExist`: 백업 50개가 있을 때 `create` → `BusinessException`(`SCHEDULE_BACKUP_LIMIT_REACHED`), `backupRepository.delete` 호출 없음, `save` 호출 없음.
  - `ScheduleBackupServiceTest.create_keepsAll_belowLimit`: 49개일 때 성공, `replacedBackupId`가 null, 삭제 없음.
  - 같은 `requestId` 중복 요청은 50개여도 409 없이 기존 백업을 돌려준다(`create_duplicateRequest_atLimit_returnsExisting`).
  - `ScheduleBackupControllerTest`: 50개일 때 POST → 409, `$.code == "SCHEDULE_BACKUP_LIMIT_REACHED"`. 목록 `$.maxBackups == 50`(기존 `value(3)` 수정).
  - `SchedulePayloadInspectorTest`: `{"version":3,"items":[{...}]}` + schemaVersion 3 → 통과(`archivedCount` 0). schemaVersion 4 → `UNSUPPORTED_SCHEDULE_BACKUP_VERSION`.
- [ ] **Step 2: 실행해 실패 확인** — `./gradlew test --tests "*ScheduleBackupServiceTest" --tests "*ScheduleBackupControllerTest" --tests "*SchedulePayloadInspectorTest"` → 새 테스트 FAIL.
- [ ] **Step 3: 구현** — 동의 행 잠금(`findForUpdate`)과 중복 `requestId` 확인 뒤, `existing.size() >= MAX_BACKUPS`면 `BusinessException(SCHEDULE_BACKUP_LIMIT_REACHED)`. 교체 루프와 `flush`를 지운다. `CreateResponse`의 `replacedBackupId`에는 null.
- [ ] **Step 4: 실행해 통과 확인** — 같은 명령 PASS. 그다음 `./gradlew test` 전체(DB 테스트는 `SPRING_DATASOURCE_PASSWORD` 없으면 실패하는 알려진 제한 — 결과에 그대로 적는다).
- [ ] **Step 5: 문서** — API 문서의 3개·교체 설명을 50개·409로, 4-1 키 교체의 "최대 3개라 자연히 사라짐"을 "기록은 사용자가 지울 때까지 남으므로 예전 키를 오래 유지해야 할 수 있다"로, 3절 용량 "계정당 최대 약 25 MiB"로, 8절 결정 4에 2026-12-05 변경을 적는다.
- [ ] **Step 6: 커밋** — `feat(backend): 일정 서버 저장 50개 한도와 형식 v3`

### Task 2: 백엔드 — 기록 이름(`label`) 암호화

**Files:**
- Modify: `.../schedule/dto/ScheduleBackupCreateRequest.java` (`@Size(min = 1, max = 60) String label`, 선택)
- Modify: `.../schedule/dto/ScheduleBackupSummary.java` (`String label` 추가, `from(ScheduleBackup, String label)`)
- Modify: `.../schedule/entity/ScheduleBackup.java` (`label_key_version int NULL`, `label_nonce bytea NULL`, `label_ciphertext bytea NULL`)
- Modify: `.../schedule/service/ScheduleBackupCipher.java` (`encryptLabel(String, long userId, UUID publicId)`, `decryptLabel(Encrypted, long, UUID)` — AAD 접두어를 payload와 다르게 `"schedule-backup-label:"`)
- Modify: `.../schedule/service/ScheduleBackupService.java` (만들기 때 label 암호화, 목록·내려받기 때 복호화)
- Modify: `.../schedule/controller/ScheduleBackupRequestReader.java` (`label` 읽기·검증: 문자열, 공백만 아님, 1~60자(코드 포인트), 아니면 400 `INVALID_SCHEDULE_BACKUP`)
- Test: `ScheduleBackupCipherTest`, `ScheduleBackupServiceTest`, `ScheduleBackupControllerTest`, `ScheduleBackupRequestReaderTest`, `ScheduleBackupPersistenceTest`
- Docs: `backend/docs/schedule-backup-api.md` 1-2·1-3·4·4-1·6절

**Interfaces:**
- Produces: 만들기 요청 선택 필드 `"label": String`. 목록·만들기·내려받기 응답의 `backup.label`: 문자열 또는 null.

- [ ] **Step 1: 실패 테스트**
  - Cipher: `labelRoundTrip`(암호화→복호화 같음), `labelAadDiffersFromPayload`(label 암호문을 `decrypt`(payload용)로 풀면 실패), 다른 `publicId`면 실패.
  - Service: label이 있으면 목록 항목 `label`이 원래 문자열, label 없으면 null, label 복호화 실패(키 버전 없음) 시 그 항목만 `label` null이고 목록은 성공.
  - Reader/Controller: label 61자 → 400, 빈 문자열·공백만 → 400, 숫자 → 400, 없음 → 201.
  - Persistence: label 열 왕복(DB 필요, 알려진 제한).
- [ ] **Step 2: 실행해 실패 확인** — `./gradlew test --tests "*ScheduleBackup*"` → FAIL.
- [ ] **Step 3: 구현** — 위 Files 대로. 평문 label은 엔티티·로그에 두지 않는다. 복호화 실패는 WARN 없이 null(내려받기의 500과 다르게 목록을 깨지 않음). 로그에는 backupId와 오류 종류만.
- [ ] **Step 4: 통과 확인** — 같은 명령 PASS, `./gradlew test` 전체.
- [ ] **Step 5: 문서** — 1-3 요청 예시에 `label`, 1-2 목록 예시에 `label`, 4절 열 3개, 4-1에 "label도 같은 키, 다른 AAD", 6절에 label 로그 금지.
- [ ] **Step 6: 보안 점검** — `backend/`에서 `security-reviewer`로 점검(암호화·입력 검증). 보고를 사용자에게 전달하고 수정은 요청 시.
- [ ] **Step 7: 커밋** — `feat(backend): 일정 서버 기록 이름 암호화 저장`

### Task 2A: 백엔드 — 여러 개 삭제 API

**Files:**
- Modify: `backend/src/main/java/com/tripbler/backend/schedule/controller/ScheduleBackupController.java` (`@PostMapping("/delete")`, 응답 `Cache-Control: no-store`)
- Create: `.../schedule/dto/ScheduleBackupBulkDeleteResponse.java` (`List<String> deletedIds`)
- Modify: `.../schedule/controller/ScheduleBackupRequestReader.java` (`backupIds` 읽기·검증: 배열, 1~50개, 중복 없음, 모두 UUID 문자열, 아니면 400 `INVALID_SCHEDULE_BACKUP`)
- Modify: `.../schedule/repository/ScheduleBackupRepository.java` (`findByUserIdAndPublicIdIn` 또는 같은 뜻의 조회 + 삭제)
- Modify: `.../schedule/service/ScheduleBackupService.java` (`deleteMany(String subject, List<UUID> ids) -> List<UUID>`: `WRITE_LIMITS` 1회 차감 → 동의 행 잠금(`findForUpdate`) → 내 기록 중 고른 id만 지움 → 지운 id 반환)
- `SecurityConfig`는 바꾸지 않는다(`/api/v1/schedule-backups/**`가 이미 인증 필요). 테스트로 401을 확인한다.
- Test: `ScheduleBackupServiceTest`, `ScheduleBackupControllerTest`, `ScheduleBackupRequestReaderTest`
- Docs: `backend/docs/schedule-backup-api.md` (여러 개 삭제 절 추가, 호출 한도 표에 "삭제·동의 변경 묶음 1회")

**Interfaces:**
- Produces: `POST /api/v1/schedule-backups/delete`, 본문 `{"backupIds":["<UUID>", ...]}` → 200 `{"deletedIds":["<UUID>", ...]}`. 없는 id·다른 사용자 id는 건너뛰고 알리지 않는다.

- [ ] **Step 1: 실패 테스트**
  - Service: 내 기록 3개 중 2개 지움 → `deletedIds` 2개, 남은 1개. 없는 id 섞임 → 있는 것만 지움. **다른 사용자 id → 지우지 않고 `deletedIds`에 없음(IDOR)**. 한도 1회만 차감(50개를 골라도). 동의 행 잠금을 먼저 잡음.
  - Reader/Controller: 0개·51개·중복·UUID 아님·`backupIds` 없음·배열 아님 → 400 `INVALID_SCHEDULE_BACKUP`. 로그인 없음 → 401. 한도 초과 → 429와 `Retry-After`. 성공 → 200, `no-store`.
- [ ] **Step 2: 실패 확인** — `./gradlew test --tests "*ScheduleBackup*"` → FAIL.
- [ ] **Step 3: 구현** — 위 Files. 로그에는 사용자 id와 개수만 남기고 기록 id 목록·이름은 남기지 않는다.
- [ ] **Step 4: 통과 확인** — 같은 명령 PASS, `./gradlew test` 전체(DB 테스트 제한은 그대로 적는다).
- [ ] **Step 5: 문서** — API 문서에 요청·응답·오류·호출 한도와 "없는 id·다른 사용자 id는 조용히 건너뜀"을 적는다.
- [ ] **Step 6: 보안 점검** — Task 2의 `security-reviewer` 점검에 함께 넣어도 된다(소유권 검사·입력 검증·한도). 보고는 사용자에게 전달하고 수정은 요청 시.
- [ ] **Step 7: 커밋** — `feat(backend): 일정 서버 기록 여러 개 삭제 API`

### Task 3: 앱 — 저장 형식 v3와 휴지통 모델

**Files:**
- Modify: `lib/models/schedule/schedule_data.dart` (`ArchivedScheduleItem` → `TrashedScheduleItem`, `ScheduleData.archived` → `trashed`)
- Modify: `lib/services/schedule/schedule_payload.dart`
- Create: `test/services/schedule_payload_test.dart`
- Modify: `test/services/schedule_storage_service_test.dart` (archived 사용부)

**Interfaces:**
- Produces:
  - `class TrashedScheduleItem { final ScheduleItem item; final DateTime trashedAt; Map<String, Object?> toJson(); static TrashedScheduleItem? tryParse(Object?); bool matchesJson(Map); bool isExpired(DateTime now); }` — `isExpired`: `!now.isBefore(trashedAt.add(retention))`.
  - `static const Duration TrashedScheduleItem.retention = Duration(days: 30);`
  - `ScheduleData({List<ScheduleItem> items, List<TrashedScheduleItem> trashed})`
  - `SchedulePayload.formatVersion = 3`, `SchedulePayload.encode(ScheduleData)`(trashed 포함), `SchedulePayload.encodeForServer(List<ScheduleItem> items)` → `{"version":3,"items":[...]}`.

- [x] **Step 1: 실패 테스트** (`schedule_payload_test.dart`)
  - `encode`/`decode` 왕복: items 2개 + trashed 1개 → 같은 값, `changed == false`.
  - `encodeForServer([a])`의 JSON에 `trashed` 키가 없고 `version == 3`.
  - v2 `{"version":2,"items":[a(09:00)],"archived":[b(08:00, archivedAt)]}` → items 순서 `[b, a]`(ScheduleOrder.insert), trashed 비어 있음, `changed == false`, `unreadable == 0`.
  - v2에서 archived의 id가 items와 겹치면 앞의 것(items)을 살리고 `unreadable == 1`.
  - v1은 지금처럼 날짜순, `changed == false`.
  - v4 → `newerVersion`.
  - `TrashedScheduleItem.isExpired`: trashedAt + 30일 정각 → true, 30일 - 1초 → false, trashedAt이 now보다 미래 → false.
- [x] **Step 2: 실패 확인** — `flutter test --no-pub test/services/schedule_payload_test.dart` → FAIL(컴파일 오류).
- [x] **Step 3: 구현** — v2 `archived`는 `ArchivedScheduleItem` 대신 `ScheduleItem.tryParse`(+`archivedAt` 키 무시)로 읽어 `ScheduleOrder.insert`로 items에 넣는다. 이 이전은 `changed`를 세우지 않는다(키 `archivedAt`만 다른 것은 바뀐 값이 아님). v3의 `trashed`는 `TrashedScheduleItem.tryParse`. id 중복 검사는 items·trashed 통틀어.
- [x] **Step 4: 통과 확인** — 위 테스트와 `flutter test --no-pub test/services/schedule_storage_service_test.dart` PASS. (컴파일이 깨지는 다른 호출부는 Task 4에서 고친다 — 이 Task는 모델·형식 파일과 그 테스트만 통과하면 된다.)
- [x] **Step 5: 커밋**은 Task 4와 함께(앱 전체가 컴파일되는 시점).

### Task 4: 앱 — 휴지통 동작(Notifier)·되살리기 규칙·보관함 제거

**Files:**
- Modify: `lib/providers/schedule/schedule_provider.dart`
- Modify: `lib/domain/schedule/schedule_delete_plan.dart` (`ScheduleDeletePlan{currentRaw, items}`만 남김, `findUnbacked`·`backupSignature`·`replacedBackupAt` 삭제)
- Modify: `lib/domain/schedule/schedule_backup_rules.dart` (`inArchive` → `inTrash`, archived → trashed)
- Modify: `lib/providers/schedule/schedule_draft_provider.dart` (`delete()` → 휴지통, `archiveEditing`·`archiveFailed` 삭제)
- Modify: `lib/providers/schedule/schedule_backup_provider.dart` (`backupNow`·`isSameAsLastManual`·`rotatedOut` 삭제, `archived` → `trashed`)
- Modify: `lib/screens/schedule_backup_detail_screen.dart:262` (`'휴지통에 있음'`)
- Delete: `lib/screens/schedule_archive_screen.dart`, `test/providers/schedule_archive_order_test.dart`
- Test: `test/providers/schedule_provider_test.dart`, `test/providers/schedule_delete_all_test.dart`, `test/providers/schedule_backup_provider_test.dart`, `test/providers/schedule_edit_provider_test.dart`, 새 `test/providers/schedule_trash_test.dart`

**Interfaces:**
- Consumes: Task 3의 `TrashedScheduleItem`, `ScheduleData.trashed`.
- Produces (`ScheduleNotifier`):
  - `ScheduleState.trashed: List<TrashedScheduleItem>` (최근 지운 것부터 정렬된 뷰는 화면에서)
  - `Future<ScheduleDeletePlan> prepareDelete(Set<String> ids)` — 지금 일정 중 [ids](전체 삭제면 모든 id). 불러오기 전·대상 없음이면 `ScheduleDeleteChanged`.
  - `Future<void> deleteItems(ScheduleDeletePlan plan, {Future<void> Function()? saveToServer})` — `currentRaw`가 지금과 다르면 `ScheduleDeleteChanged`. `saveToServer`가 없으면 `plan.items`를 같은 `trashedAt = now`로 휴지통에 넣는다. 있으면 먼저 부르고, 성공하면 `plan.items`를 타임라인에서 빼기만 한다(휴지통에 넣지 않음). `saveToServer`가 던지면 저장하지 않는다.
  - `Future<void> restoreFromTrash(Set<String> ids)` — `ScheduleOrder.insert`로 되돌림, id가 타임라인에 있으면 `ScheduleBackupRules.prepareRestore`처럼 새 id.
  - `Future<void> deleteFromTrash(Set<String> ids)`, `Future<void> emptyTrash()`
  - `Future<void> purgeExpiredTrash()` — 만료 항목이 없으면 저장하지 않는다.
  - 삭제: `remove`, `archive`, `unarchive`, `deleteArchived`, `prepareDeleteAll`, `deleteAll`.
- Produces (`ScheduleDraftNotifier`): `Future<ScheduleDeletePlan?> prepareDelete()`, `Future<bool> delete({Future<void> Function()? saveToServer})` — 편집 중 일정 하나를 `deleteItems`.

- [x] **Step 1: 실패 테스트** (`schedule_trash_test.dart`, 기존 harness `test/helpers/memory_schedule_storage.dart`·가짜 시계 `scheduleClockProvider` 사용)
  - 하나 삭제: `prepareDelete({'a'})` → `deleteItems` 뒤 items에 a 없음, trashed에 a(`trashedAt == 가짜 now`), 저장소에 v3로 한 번 저장.
  - 전체 삭제: 모든 일정이 같은 `trashedAt`으로 휴지통.
  - `saveToServer`가 예외 → items·trashed·저장소 모두 그대로(Review Focus 2의 Notifier 쪽).
  - `saveToServer`가 성공하면 items에서 빠지고 trashed는 그대로(휴지통에 넣지 않음), 저장소에 한 번 저장.
  - 확인 뒤 일정이 바뀌면 `ScheduleDeleteChanged`.
  - `restoreFromTrash({'a'})`: 시각 자리로 들어감, trashed에서 빠짐. 타임라인에 같은 id가 있으면 새 id.
  - `purgeExpiredTrash`: 31일 전 항목만 사라짐, 미래 `trashedAt` 항목은 남음, 만료 없음이면 `save` 호출 0회.
  - 불러온 직후 만료 항목이 있으면 자동 정리(`build`의 `_load` 뒤 `purgeExpiredTrash`).
  - 되살리기 규칙: 휴지통에 있는 일정 → `match == inTrash`, `prepareRestore`가 trashed id와 겹치면 새 id(Review Focus 4).
  - 알림: `test/providers/schedule_alarm_test.dart`의 가짜 알림으로 휴지통 이동 → 취소, 되살리기 → 예약 확인 한 건씩.
- [x] **Step 2: 실패 확인** — `flutter test --no-pub test/providers/schedule_trash_test.dart` FAIL.
- [x] **Step 3: 구현** — 위 시그니처. 앱 재개 정리: `build`에서 `AppLifecycleListener(onResume: purgeExpiredTrash)`를 만들고 `ref.onDispose`로 `dispose`. 실패한 정리는 조용히 무시(다음 기회에 다시). 기존 `_backupSignature`와 `scheduleBackupStoreProvider` 의존 삭제.
- [x] **Step 4: 기존 테스트 고치기** — 위 Test 목록에서 보관함·전체 삭제 백업 관련 테스트를 휴지통 동작으로 바꾸거나 지운다(지운 테스트 이름을 커밋 메시지 본문에 적는다).
- [x] **Step 5: 통과 확인** — `flutter test --no-pub test/providers test/services` PASS, `flutter analyze --no-pub lib test`(화면 컴파일 오류는 Task 6·7에서 고칠 것이 남았다면 이 단계에서 최소 수정으로 컴파일만 맞춘다: `main_screen.dart`의 보관함 버튼 제거, `schedule_editor_sheet.dart`의 `보관함으로 이동` 제거).
- [x] **Step 6: 커밋** — `feat: 일정 휴지통 저장 형식 v3와 보관함 제거`

### Task 5: 앱 — 서버 기록(Provider·API·이름)

**Files:**
- Modify: `lib/models/schedule/schedule_server_backup.dart` (`ScheduleServerBackupSummary.label: String?`)
- Modify: `lib/services/schedule/schedule_server_backup_api.dart` (`create(..., String? label)`, `limitReachedCode = 'SCHEDULE_BACKUP_LIMIT_REACHED'`, `deleteMany(String authorization, List<String> ids) -> Future<List<String>>`, 경로는 `lib/core/config/api_config.dart`에)
- Modify: `lib/providers/schedule/schedule_server_backup_state.dart` (`ScheduleServerBackupFailure.limitReached`, 409+코드 매핑, 기본 `maxBackups = 50`, `bool get isFull => entries.length >= maxBackups`, `ScheduleServerBackupEntry.isDownloaded`)
- Modify: `lib/providers/schedule/schedule_server_backup_provider.dart`
- Create: `lib/domain/schedule/schedule_record_label.dart`
- Test: `test/providers/schedule_server_backup_provider_test.dart`, `test/providers/schedule_server_backup_overlap_test.dart`, `test/services/schedule_server_backup_api_test.dart`, `test/helpers/fake_schedule_server_backup_api.dart`, 새 `test/domain/schedule_record_label_test.dart`

**Interfaces:**
- Consumes: Task 3 `SchedulePayload.encodeForServer`, Task 2A `POST …/schedule-backups/delete`.
- Produces:
  - `ScheduleRecordLabel.of(List<ScheduleItem> items) -> String` — 일정 1개: `"<제목> · M/d"`. 여러 개: `"<첫 일정(가장 이른 startsAt)의 place.name, 없으면 제목> · M/d~M/d"`(같은 날이면 `M/d` 하나). 보내기 전 정리(서버 거절 방지, 2026-12-05 사용자 결정 "검사 완화"): 제어 문자(Cc)·U+2028/U+2029는 공백으로 바꾸고 연속 공백은 하나로, 짝 없는 서로게이트는 지우고, 결합 문자는 글자 하나에 2개까지만 남긴다. 그다음 **60 코드 포인트**(서버 기준) 안에 들도록 grapheme 경계에서 잘라 `…`을 붙인다(`…` 포함 60). 정리 뒤 보이는 글자가 없으면 `"기록"`.
  - `ScheduleServerBackupNotifier.saveRecord(List<ScheduleItem> items, {bool consent = false}) -> Future<void>` — `encodeForServer(items)` + `ScheduleRecordLabel.of(items)`로 만든다. 동의·크기·`isFull`(→ `ScheduleServerBackupException(statusCode: 409, code: limitReachedCode)`) 확인은 지금 `backupNow`와 같다.
  - `Future<ScheduleServerBackupEntry?> openEntry(String id)` — 원문이 없으면 그 줄만 내려받아 상태에 넣고 돌려준다(지금 `retryDownload` 대체).
  - `delete(Set<String> ids)` — 지금은 id마다 `_api.delete`를 부른다(20개 넘으면 429). 1개면 `_api.delete`, 2개 이상이면 `_api.deleteMany` **한 번**(Task 2A). 끝나면 지금처럼 목록을 다시 불러온다. 실패하면 예외를 그대로 올려 화면이 선택 모드를 유지하게 한다.
  - 삭제: `backupNow`, `isSameAsLast`, `withdraw`, `rotatedOut`, `lostIfDeleted`, `deleteImpact`, `retryDownload`. (`ScheduleServerBackupApi.withdrawConsent`는 백엔드 계약 그대로 두되 앱에서 부르지 않는다. 탈퇴 확인창 문구는 그대로.)
- `load()`: 동의·목록만 받고 원문은 내려받지 않는다. 모든 entry는 `raw == null, failure == null`(내려받기 전).

- [x] **Step 1: 실패 테스트**
  - 레이블: 일정 1개 / 같은 날 여러 개 / 여러 날(장소 있음·없음) / 61자 제목 잘림 / 이모지 많은 제목이 grapheme 중간에서 잘리지 않고 60 코드 포인트 이하 / 줄바꿈·탭 든 제목 → 공백 / 결합 문자 59개 → 2개 / 제어 문자만 있는 제목 → "기록".
  - Provider: 목록 50개 → `fetchPayload` 호출 0회(Review Focus 5). `isFull`이면 `saveRecord`가 409 예외, API `create` 호출 0회. 서버가 409를 주면 `limitReached`. `create` 요청 본문에 `label`과 `"version":3`, `trashed` 없음. `openEntry`가 원문을 받아 `isReadable`.
  - API: 409 + 코드 → `ScheduleServerBackupException.code == limitReachedCode`. 목록 `label` 파싱(없으면 null, 문자열 아니면 null로 무시). `deleteMany`가 `POST …/delete`에 `{"backupIds":[...]}`를 보내고 `deletedIds`를 읽음, 429 → 예외.
  - Provider: `delete({a, b, …25개})` → `deleteMany` 1회, `delete` 0회. `delete({a})` → `delete` 1회. `deleteMany` 실패 → 예외, 목록 다시 불러옴.
- [x] **Step 2: 실패 확인** — `flutter test --no-pub test/domain/schedule_record_label_test.dart test/providers/schedule_server_backup_provider_test.dart test/services/schedule_server_backup_api_test.dart` FAIL.
- [x] **Step 3: 구현** — 위 시그니처.
- [x] **Step 4: 통과 확인** — 같은 명령 + `test/providers/schedule_server_backup_overlap_test.dart` PASS.
- [x] **Step 5: 커밋** — `feat: 일정 서버 기록 50개·이름·지연 내려받기`

### Task 6: 앱 — 삭제 확인창(서버에 저장하기)

**Files:**
- Create: `lib/widgets/schedule/schedule_trash_confirm_dialog.dart` (하나·전체 공용 확인창)
- Modify: `lib/widgets/schedule/schedule_delete_all_action.dart`
- Modify: `lib/widgets/schedule/schedule_editor_sheet.dart` (`_delete`가 같은 확인창 사용)
- Test: `test/screens/schedule_delete_all_test.dart`, `test/screens/schedule_edit_test.dart`

**Interfaces:**
- Consumes: Task 4 `prepareDelete`/`deleteItems`, `ScheduleDraftNotifier.prepareDelete`/`delete`; Task 5 `saveRecord`, `isFull`, `consented`.
- Produces: `Future<bool?> showScheduleTrashConfirm(BuildContext, {required ScheduleDeletePlan plan, required bool single})` → `null` 취소, `true`/`false` = 서버에 저장하기 선택 여부. 키: `schedule-trash-save-server`(칸), `schedule-confirm-trash`(확인 버튼).

- [x] **Step 1: 실패 위젯 테스트**
  - 하나 삭제: 제목 "일정을 지울까요?", 칸 기본 꺼짐, 안내 "휴지통으로 옮겨요. 30일 동안 되살릴 수 있어요.", 버튼 `휴지통으로 옮기기`. 확인 → 휴지통으로, 서버 API 호출 0회.
  - 칸을 켜면 안내가 "서버에 저장하고 타임라인에서 지워요. 휴지통에는 넣지 않아요. …", 버튼이 `서버에 저장하고 지우기`로 바뀐다.
  - 전체 삭제: 제목 "일정 N개를 지울까요?" + 기간.
  - 로그아웃: 칸 비활성 + "로그인하면 서버에 저장할 수 있어요".
  - 가득 참(`isFull`): 칸 비활성 + 가득 참 문구. 서버 목록을 불러오지 못함: 칸 비활성 + 이유.
  - 동의 전 + 칸 켜고 확인 → 동의 창. 동의 안 함 → 아무것도 지우지 않고 확인창으로 돌아감.
  - 칸 켜고 서버가 오프라인 → 일정 그대로, 스낵바에 지금 4-1 오류 문구(Review Focus 2).
  - 칸 켜고 성공 → 서버 기록 1개 생성(가짜 API의 payload에 지운 일정만), 일정은 타임라인에서 빠지고 **휴지통에는 없음**.
- [x] **Step 2: 실패 확인** — `flutter test --no-pub test/screens/schedule_delete_all_test.dart test/screens/schedule_edit_test.dart` FAIL.
- [x] **Step 3: 구현** — 확인창을 열기 전에 로그인 상태면 `scheduleServerBackupProvider.notifier.ensureLoaded()`를 부른다. 확인 뒤 순서: (칸 켬) 동의 확인 → `deleteItems(plan, saveToServer: () => saveRecord(plan.items, consent: true))`. 지금의 "백업에 없는 일정"·직접 백업 교체 문구는 없앤다.
- [x] **Step 4: 통과 확인** — 같은 명령 PASS.
- [x] **Step 5: 커밋** — `feat: 일정 삭제를 휴지통으로, 서버에 저장하기 선택`

### Task 7: 앱 — 보관함 화면(휴지통 | 서버 저장)

**Files:**
- Modify: `lib/screens/schedule_backup_screen.dart` (제목 "보관함", `ScheduleBackupLocation { trash, server }`, 탭 "휴지통"·"서버 저장")
- Create: `lib/widgets/schedule/schedule_trash_view.dart` (휴지통 목록 + 아래 "예전 백업" 묶음)
- Modify: `lib/widgets/schedule/schedule_device_backup_view.dart` → "예전 백업" 묶음 위젯으로 축소(`지금 백업` 제거, 항목 없으면 숨김)
- Modify: `lib/widgets/schedule/schedule_server_backup_view.dart` (`지금 백업` 버튼·"마지막과 같음" 안내·`서버 백업 끄기` 제거, 가득 참 안내, 이름·"기록"·일정 수 `itemCount + archivedCount`, 줄 탭 → `openEntry` 후 상세, 삭제 확인창 "이 기록을 지우면 되돌릴 수 없어요")
- Modify: `lib/screens/main_screen.dart` (상단 바: 전체 삭제 + 보관함 버튼만, 아이콘 `Icons.inventory_2_outlined`, 키 `schedule-open-backup` 유지)
- Modify: `lib/screens/schedule_screen.dart:79-85` (`확인` → 휴지통 탭)
- Test: `test/screens/schedule_backup_archive_test.dart` → `test/screens/schedule_trash_test.dart`로 이름 바꿔 고침, `test/screens/schedule_server_backup_test.dart`, `test/widgets/schedule_top_bar_layout_test.dart`, `test/screens/schedule_screen_test.dart`

**Interfaces:**
- Consumes: Task 4 휴지통 메서드, Task 5 `openEntry`·`isFull`·`label`.
- Produces: 키 `schedule-trash-restore-<id>`, `schedule-trash-delete-<id>`, `schedule-trash-empty`.

- [x] **Step 1: 실패 위젯 테스트**
  - 휴지통: 최근 지운 것부터, "N일 남음"(남은 시간을 일 단위로 올림: 29일 23시간 → "30일 남음", 1시간 → "1일 남음"), 되살리기 → 타임라인에 돌아옴, 영구 삭제·비우기는 확인창 뒤 사라짐, 불러오기 실패면 버튼 비활성.
  - 예전 백업: 기기 백업 저장소에 항목이 있으면 묶음이 보이고 상세로 감, 없으면 묶음 없음, `지금 백업` 없음.
  - 서버 여러 개 지우기: 줄을 길게 누르면 선택 모드(누른 줄 골라짐, 위 "1개 선택"), 다른 줄 누르면 2개, `전체 선택` → 모두·버튼이 `선택 해제`로, `삭제 (N)` → 확인창 → 고른 기록만 사라지고 선택 모드 끝, 닫기(X)·탭 바꾸기로 선택 모드 끝, 줄마다 `삭제`는 선택 모드가 아닐 때 그대로. 25개 골라 삭제 → 가짜 API의 `deleteMany` 1회. 삭제 실패 → 기록 그대로, 선택 모드 유지, 오류 문구.
  - 서버 저장: 이름 있는 줄/없는 줄("기록"), `schedule-server-backup-now`·서버 저장 끄기 버튼 없음, 50개면 가득 참 문구, 줄 탭 → 원문 내려받아 상세.
  - 상단 바: 일정 탭 버튼이 2개(전체 삭제·보관함), 툴팁 "보관함".
  - 읽지 못한 일정 알림 `확인` → 보관함의 휴지통 탭.
- [x] **Step 2: 실패 확인** — `flutter test --no-pub test/screens test/widgets/schedule_top_bar_layout_test.dart` FAIL.
- [x] **Step 3: 구현** — 위 Files.
- [x] **Step 4: 통과 확인** — `flutter test --no-pub test` 전체 PASS, `flutter analyze --no-pub lib test`, 변경 파일 450줄 확인(`wc -l`).
- [x] **Step 5: 커밋** — `feat: 일정 보관함 화면을 휴지통과 서버 저장으로`

### Task 8: 문서·디자인·점검·진행 기록

- [x] `docs/mockups/schedule.md` 4절(보관함·백업 위치·개수·백업 동작·삭제 확인창·일정 전체 삭제·앱 구현과 다른 점)과 4-1(기기 백업과의 관계·개수·목록 상태 표)을 4-2(설계, 이미 추가됨)에 맞춰 구현 상태로 고치고 "설계 변경 예정" 안내와 4-2의 "미구현"을 정리한다. 목업 `schedule-backup.html`은 이미 새 설계다(2026-12-05). `AGENTS.md`의 화면 설명에 보관함이 있으면 고친다.
- [x] `design-improver`로 Task 6·7 화면(확인창, 보관함 두 탭)을 다듬는다. 뒤에 `flutter test --no-pub test/screens` 다시 PASS.
- [x] `code-inspector`(model: sonnet)로 전체 점검 → 보고를 사용자에게 전달(수정은 요청 시).
- [x] `git diff --check`, 변경 파일 목록 확인.
- [x] `D:\personal_project\progress\2026-12.md`에 완료 항목, `progress.md`의 남은 일·미검증(실기기 확인, 실제 서버 409·label 왕복, DB 테스트) 갱신.
- [x] 커밋 — `docs: 일정 휴지통·서버 기록 문서 갱신`
