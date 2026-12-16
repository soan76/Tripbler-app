# 일정 여행 그룹 구현 계획

> **For agentic workers:** 작업 단위로 서브에이전트를 쓰거나 순서대로 실행한다. 단계는 체크박스(`- [ ]`)로 추적한다.

> **상태: 보류 (사용자 결정 2026-12-10).** 지금은 저장 형식 v3를 유지하고, 이 계획(v4)은 서버를 배포할 때 시작한다. 그전에는 `SchedulePayload.formatVersion`과 서버 `MAX_SCHEMA_VERSION`을 3으로 두고 아래 작업을 실행하지 않는다. 시작 조건과 순서는 맨 아래 "순서"를 따른다. v4 이전에 여행 그룹이 필요해지면 v3용 로컬 저장 방식을 먼저 정하고 계획을 따로 쓴다.

**Goal:** 일정 탭을 여행 카드 목록 → 여행 상세(기존 타임라인) 구조로 바꾸고, 삭제·휴지통·서버 저장·되살리기를 여행 단위로 처리한다(저장 형식 v4).

**Architecture:** 여행은 `ScheduleData.trips`로 일정 저장값 안에 두고, 일정은 `tripId`로 소속을 가진다. 휴지통 항목은 일정 하나가 아니라 "보관 묶음"(한 번의 삭제 × 원래 여행)이다. 서버 기록은 여행 하나당 하나이며 원문은 `{version:4, trip, items}`이다. 화면은 `ScheduleScreen`이 선택된 여행이 없으면 여행 목록, 있으면 기존 타임라인을 보여준다.

**Tech Stack:** Flutter·Riverpod 3, shared_preferences / Spring Boot 4.1·Java 17, AES-256-GCM(기존).

**Spec:** `docs/mockups/schedule/trips.md`의 "설계·목업 갱신 (2026-12-06): 여행 그룹"(저장 형식 v4 계약 포함), 목업 `docs/mockups/schedule.html` + `schedule-trips.js`·`schedule-archive.js`·`schedule-records.js`. 데이터 규칙 기준은 `node docs/mockups/schedule-archive.test.cjs`.

## 시작 전 결정할 것

| # | 내용 | 추천 |
| --- | --- | --- |
| D1 | 작업 브랜치 | 지금 커밋하지 않은 휴지통 후속 수정(M1·M2·주석)을 먼저 `feature/schedule-trash`에 커밋하고, 거기서 `feature/schedule-trips`를 만든다. |
| D2 | 여러 여행 서버 저장과 생성 한도(1분 5회·하루 30회) 충돌 | 6개 이상 여행을 서버에 저장하며 지우면 6번째부터 429가 난다. **일괄 생성 API**(B2)를 추가하고 한 요청을 생성 1회로 센다. 대안: 서버 저장은 한 번에 5개까지만 허용(앱만 수정). |
| D3 | 면세가 따라갈 여행 | `DutyFreeTravel`에 `tripId`를 두고 면세 여행 정보 시트에서 여행을 고른다. 이전 직후에는 "기존 여행"에 연결. 여행이 지워지면 연결을 끊고 수동 입력 상태로 둔다. |
| D4 | "읽지 못한 일정이 있어요" 안내의 `확인` 이동 대상 | 예전 백업 화면이 없어지므로 이동하지 않고 안내만 닫는다(원본 보존은 그대로). |
| D5 | 백엔드 `trip.title` 길이 검사 단위 | 서버는 grapheme을 세지 않고 코드 포인트 상한(예: 400)만 둔다. 50글자 규칙은 앱이 지킨다. 기록 이름(`label`) 60 코드 포인트는 그대로이며, 앱은 제목이 60 코드 포인트를 넘으면(이모지 등) 잘라서 보낸다. |

## Global Constraints

- 여행 제목: 필수, 1~50 grapheme. 비교 키는 `trim → NFC → 연속 공백 1칸 → 소문자`. 표시는 입력값 유지.
- 보관 위치(휴지통 / 서버)별로 독립적으로 `제목 (n)` 번호를 붙인다. 기준은 `baseTitle`, 50 grapheme 안에서 기준 제목을 잘라 붙이고 다시 검사한다. 사용자 숫자는 지우지 않는다.
- 저장 형식 v4: 루트 `{version:4, trips, items, trashed}`. `trashed[]`는 `{id, sourceTripId, title, baseTitle, tripCreatedAt, trashedAt, items}`. 서버 원문은 `{version:4, trip:{id,title,baseTitle,createdAt}, items}`.
- 30일 휴지통 기준은 묶음의 `trashedAt`. 다른 삭제의 묶음은 합치지 않는다(기한이 늘지 않게).
- 되살리기는 **여행 전체만**(휴지통·서버). 휴지통 개별 일정 영구 삭제는 유지. 서버 기록은 되살린 뒤에도 남는다.
- 예전 백업 UI는 없앤다. 읽기 실패 원본 보존 장치는 유지한다.
- ID: 여행·보관 묶음·충돌 일정은 UUID v4. `uuid` 패키지를 더하지 않고 `Random.secure()`로 만드는 작은 함수(`lib/domain/schedule/schedule_ids.dart`)를 쓴다. grapheme 계산은 `characters` 패키지(Flutter SDK가 이미 고정)를 `pubspec.yaml`에 명시해 쓴다.
- 프로젝트 규칙: 코드 파일 450줄 이하, Dart 변경 파일마다 `dart format` + `flutter analyze --no-pub <경로>`, 테스트는 `flutter test --no-pub <경로>`. 백엔드는 `backend/`에서 `./gradlew test --tests ...`.
- 로그에 일정 원문·여행 제목·기록 이름을 남기지 않는다.
- 커밋 메시지 끝: 빈 줄 + `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. 커밋·푸시는 사용자가 요청할 때만.

## Review Focus

1. **v3 → v4 이전**: 활성 일정·휴지통·귀국 표시·순서·ID를 잃지 않고 "기존 여행" 하나로 옮긴다. 휴지통은 `trashedAt`별 묶음으로 나뉘고 만료 시각이 그대로다. 저장 실패 시 원본을 덮어쓰지 않고, 다음 실행에서 같은 여행 ID를 다시 만들지 않는다. → F2.
2. **제목 번호 규칙**: 같은 삭제 안의 중복, 50글자 경계(이모지·결합 문자), `아이 (3)` → `아이 (3) (1)`, 재보관 시 번호가 겹치지 않음. 목업 테스트와 같은 표로 Dart 테스트를 만든다. → F1.
3. **서버 저장 실패 원자성**: 여러 여행 중 하나라도 서버 저장이 실패하면 아무 것도 지우지 않는다(일괄 생성이면 한 요청, 아니면 성공한 기록은 남고 일정은 안 지움 — 안내 문구 필요). → F4·B2.
4. **되살리기 합치기**: 원래 여행이 있으면 합치고(제목 덮어쓰지 않음), 없으면 같은 ID로 재생성, 같은 제목의 다른 여행과 합치지 않음. 일정 ID 충돌은 새 ID, 귀국 표시는 기존 것 우선. → F3.
5. **귀국 일정·면세**: 귀국 표시는 여행마다 하나. 면세는 연결된 여행의 귀국 일정만 따른다. → F3·F5.
6. **백엔드 호환**: v1~v3 기록 생성·조회가 그대로 되고, v4는 `trip` 참조·개수·길이를 검사한다. → B1.

---

## 백엔드 작업 (`backend/`, Claude를 `backend/`에서 실행)

### B1: 일정 백업 원문 v4 허용·검증

**Files:** `schedule/service/ScheduleBackupPolicy.java`, `schedule/service/SchedulePayloadInspector.java`, 해당 테스트, `docs/schedule-backup-api.md`

- [ ] `MAX_SCHEMA_VERSION` 3 → 4. 여행 제목 상한 상수 추가(D5, 예: `MAX_TRIP_TITLE_CODE_POINTS = 400`).
- [ ] Inspector: `version == 4`이면
  - `trip` 객체 필수: `id`(UUID 형식 문자열), `title`·`baseTitle`(비어 있지 않은 문자열, 상한 이하), `createdAt`(ISO 문자열).
  - `items` 배열 필수, 각 항목의 `tripId`가 있으면 `trip.id`와 같아야 함(없으면 거부할지 결정: 앱은 항상 넣으므로 **필수**로 한다).
  - `trashed`·`archived`가 있으면 거부(서버 원문에는 휴지통이 없다). `archivedCount`는 0.
  - 항목 수 `MAX_ENTRIES`, 원문 크기 `MAX_PAYLOAD_BYTES` 검사는 기존 그대로.
- [ ] v1~v3 검사 경로는 바꾸지 않는다.
- [ ] 테스트(`SchedulePayloadInspectorTest`, 서비스·컨트롤러 테스트): v4 정상, `trip` 없음, `id` 형식 오류, 빈 제목, 제목 상한 초과, `tripId` 불일치, `trashed` 포함, 버전 5 거부, v3 정상 유지.
- [ ] 문서 `docs/schedule-backup-api.md`: 원문 v4 형식, 검증 오류 코드, 앱 적용 순서(서버 먼저 배포).
- [ ] `./gradlew test --tests "*Schedule*"` → 영향이 넓으면 `./gradlew test`(DB 필요, 사용자 실행).

### B2: 일괄 생성 API (D2에서 승인 시)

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

---

## 프론트 작업 (저장소 루트)

### F0: 준비

- [ ] D1에 따라 휴지통 후속 수정 커밋 → `git switch -c feature/schedule-trips`.
- [ ] 450줄 근접 파일 확인: `schedule_draft_provider.dart`(449), `schedule_timeline.dart`(445), `schedule_server_backup_view.dart`(425), `schedule_editor_sheet.dart`(419). 이번 작업에서 이 파일에 기능을 더하면 같은 작업에서 책임 단위로 나눈다(아래 각 작업에 표시).

### F1: 모델·제목 규칙

**Files:** `lib/models/schedule/schedule_trip.dart`(새), `lib/models/schedule/schedule_data.dart`, `lib/models/schedule/schedule_item.dart`(또는 현재 일정 모델 파일), `lib/domain/schedule/trip_title.dart`(새), `lib/domain/schedule/schedule_ids.dart`(새), `pubspec.yaml`(`characters`)

- [ ] `ScheduleTrip{id, title, baseTitle, createdAt}`.
- [ ] `ScheduleItem`에 `tripId` 추가(`copyWith`·JSON).
- [ ] `TrashedTripGroup{id, sourceTripId, title, baseTitle, tripCreatedAt, trashedAt, items}`가 지금의 `TrashedScheduleItem`을 대신한다.
- [ ] `ScheduleData{trips, items, trashed}`.
- [ ] `TripTitle`: `length`(grapheme), `key`, `validate(title, existing, {excludeId})` → 오류 종류(빈 값 / 50자 초과 / 중복), `unique(title, usedTitles, {baseTitle})`.
- [ ] `newUuid()`.
- [ ] 테스트 `test/domain/schedule/trip_title_test.dart`: 목업 테스트의 제목 사례를 그대로 옮김(번호, 50글자 경계, 이모지·결합 문자, 사용자 숫자, 대소문자·NFC·공백).

### F2: 저장 형식 v4·이전

**Files:** `lib/services/schedule/schedule_payload.dart`(필요하면 `schedule_payload_migration.dart`로 분리), 일정 저장 Service, 테스트

- [ ] `formatVersion` 4. `encode(data)`, `encodeForServer(trip, items)` → `{version:4, trip, items}`.
- [ ] `decode`: v4 그대로 읽기. v1~v3은 기존 파서로 읽은 뒤 "기존 여행" 하나 생성(`createdAt`=이전 시각), 모든 활성 일정에 `tripId`, 휴지통은 `trashedAt`이 같은 것끼리 묶음으로(`sourceTripId`=기존 여행 ID, 제목 "기존 여행", 번호 규칙 적용). 일정이 없으면 빈 v4(여행 없음).
- [ ] 이전 결과는 저장에 성공해야 확정. 저장 전에 원문을 기존 보존 키에 복사하고, 실패하면 원래 값을 그대로 둔다. 다음 실행에서 다시 이전해도 결과가 같도록 이전 여행 ID를 원문과 함께 보존하거나(보존 키), 첫 성공 저장 뒤에만 쓰이게 한다.
- [ ] 서버 원문 decode: v4는 `trip` 포함 결과, v1~v3은 `trip == null`(구형 기록).
- [ ] 상위 버전(5 이상)·손상 데이터는 기존 정책(원본 보관·쓰기 차단).
- [ ] 테스트: v3(활성 + 휴지통 두 시각 + 귀국 표시) → v4 결과, v2·v1, 빈 값, 저장 실패 시 원본 유지, 왕복(encode→decode), 서버 원문 v4·v3.

### F3: 일정 Notifier 여행 단위

**Files:** `lib/providers/schedule/schedule_provider.dart`(450줄 넘으면 `schedule_trash_operations.dart` 등으로 분리), `lib/domain/schedule/schedule_return.dart`, `lib/domain/schedule/trip_sort.dart`(새), 테스트

- [ ] `createTrip(title, firstItem)`: 제목 검사 후 여행과 첫 일정을 한 번에 저장. 취소하면 아무 것도 남지 않음.
- [ ] `renameTrip(id, title)`: 자기 제외 중복 검사, `title`·`baseTitle` 함께 변경.
- [ ] `add/update/move`는 `tripId` 범위 안에서 동작. 일정 순서는 여행별 배열 순서.
- [ ] `deleteItems(tripId, ids)`: 한 묶음으로 휴지통(여행은 남김). 여행 상세 전체 삭제가 이것을 쓴다. 일정 하나 삭제는 휴지통 없이 바로 지운다(사용자 결정 2026-12-16).
- [ ] `deleteTrips(ids)`: 여행마다 묶음 하나(빈 여행도 빈 묶음), 여행 제거. 번호는 휴지통 제목 기준.
- [ ] `restoreGroup(groupId)` / `restoreServerTrip(trip, items)`: 원래 ID 여행이 있으면 합치고, 없으면 같은 ID로 재생성(제목 겹치면 번호). 일정 ID 충돌 → 새 UUID, 삽입 위치 규칙, 귀국 표시는 기존 우선. 휴지통 묶음은 제거.
- [ ] `deleteFromTrash(groupId, {itemId})`, `emptyTrash()`, `purgeExpiredTrash()`(묶음 단위).
- [ ] 귀국 표시: 여행마다 하나(`ScheduleReturn.find(items, tripId)`).
- [ ] 정렬 `TripSort`: 진행 중 → 예정 → 지난 → 일정 없음, 시작일 오름차순 / 종료일 내림차순, 동률은 `createdAt` → id.
- [ ] 알림 재예약은 저장 성공 뒤(기존 규칙 유지).
- [ ] 테스트: 각 동작 + 저장 실패 시 상태 유지 + 정렬 경계(오늘 시작·오늘 끝).

### F4: 서버 기록 여행 단위

**Files:** `lib/providers/schedule/schedule_server_backup_provider.dart`, `lib/domain/schedule/schedule_record_label.dart`, 서버 백업 Service, 테스트

- [ ] `ScheduleRecordLabel.of(trip)`: 보관 제목(서버 위치 번호 적용), 60 코드 포인트로 자름(D5). 기존 기록 이름은 그대로 표시.
- [ ] `saveTrips(groups)`: 여행마다 원문·`requestId`. B2가 있으면 일괄 생성 한 번, 없으면 D2 대안(5개 제한). 남은 칸 검사는 여행 수 기준. 서버 저장이 전부 성공해야 일정 삭제.
- [ ] 서버 위치 번호: 서버 목록에 이미 보이는 기록 이름(목록 응답의 `label`)과 같은 삭제 안 제목으로 계산.
- [ ] `restore(backupId)`: 여행 전체. v4면 `trip` 그대로 `restoreServerTrip`. 구형(v1~v3)이면 화면이 받은 여행 제목으로 새 여행을 만들고 `backupId → tripId`를 저장해 다시 되살리면 같은 여행에 넣음.
- [ ] 테스트: 라벨, 일괄 저장 성공·409·오프라인(아무 것도 안 지움), v4 되살리기, 구형 되살리기 두 번(같은 여행).

### F5: 면세 여행 연결 (D3)

**Files:** `lib/models/duty_free/duty_free_travel.dart`(실제 경로 확인), `lib/providers/duty_free/duty_free_provider.dart`, 면세 여행 정보 시트, 테스트

- [ ] `DutyFreeTravel.tripId`(저장값 호환: 없으면 null).
- [ ] `_syncReturn()`은 연결된 여행의 귀국 일정만 본다. 이전 직후 null이면 "기존 여행"에 연결.
- [ ] 여행이 지워지면 연결 해제, 수동 귀국일 유지. 되살리면 다시 연결하지 않음(사용자가 고름).
- [ ] 시트에 여행 선택(목록 정렬과 같음).
- [ ] 테스트: 연결 여행 귀국일 반영, 다른 여행 귀국일 무시, 여행 삭제 후 해제.

### F6: 여행 목록·새 여행·상세 화면

**Files:** `lib/screens/schedule/schedule_screen.dart`, `lib/widgets/schedule/trip_list.dart`·`trip_card.dart`·`trip_title_field.dart`·`new_trip_sheet.dart`(새), `lib/widgets/navigation/app_top_bar.dart`, `schedule_editor_sheet.dart`(419줄 — 제목 입력을 더하면 분리), 테스트

- [ ] 여행 목록: 카드(제목 2줄, 기간, 일정 수, 상태 태그), 간격 10, 정렬. 빈 목록 안내 + 새 여행 버튼.
- [ ] 선택 모드: 상단 삭제(빨강)로 진입, 전체 선택(부분 선택), 개수, 취소, 하단 "선택한 여행 N개 삭제". 카드 누르면 선택·해제. 별도 선택 버튼 없음.
- [ ] 새 여행: 제목(입력 중 검사·저장 막기) + 첫 일정. 이후 일정 추가는 제목을 묻지 않음.
- [ ] 상세: 상단 바에 여행 제목 + 제목 수정 아이콘(접근성 "여행 제목 수정"), 뒤로 → 목록. 기존 타임라인·전체 삭제(여행 일정만)·일정 하나 삭제.
- [ ] 선택된 여행 ID를 상태로 두고, 그 여행이 사라지면 목록으로.
- [ ] D4: 읽기 실패 안내의 `확인`은 안내만 닫음.
- [ ] 위젯 테스트: 정렬 표시, 선택 모드 흐름, 제목 오류 문구, 상세 진입·뒤로, 작은 화면·긴 제목.

### F7: 삭제 확인창

**Files:** `lib/widgets/schedule/schedule_trash_confirm_dialog.dart`, `schedule_delete_all_action.dart`, 테스트

- [ ] 세 가지 제목: "이 일정을 삭제할까요?"(하나, 날짜·시각·제목, 서버 저장 칸 없이 `삭제`), "일정 N개를 지울까요?"(상세 전체), "여행 N개와 일정 M개를 지울까요?"(여행 삭제, 여행별 `제목 · 기간`).
- [ ] `서버에 저장하기`(기본 꺼짐), 칸 부족 시 비활성 + "선택한 여행을 저장할 공간이 부족해요", 로그아웃·미동의 문구는 기존 규칙.
- [ ] 버튼: "휴지통으로 옮기기" / "서버에 저장하고 지우기".
- [ ] 테스트: 세 변형 문구, 칸 부족, 실패 시 아무 것도 안 지움.

### F8: 보관함

**Files:** `lib/screens/schedule/schedule_backup_screen.dart`, `schedule_backup_detail_screen.dart`, `lib/widgets/schedule/schedule_server_backup_view.dart`(425줄 — 카드·선택을 나눔), 휴지통 뷰, 테스트

- [ ] 휴지통 탭 "휴지통 · 일정 N개": 묶음 카드(제목, 일정 수, 남은 날, 지운 날짜) → 상세(일정 목록, 일정별 삭제, "여행 전체 되살리기", 묶음 삭제). 비우기 유지.
- [ ] 서버 저장 탭: 기록 카드(제목, 기간, 저장 시각), 길게 누르기 + 선택 버튼으로 선택 삭제(기존 일괄 삭제 API). 상세에서 "여행 전체 되살리기"(구형이면 제목 입력), "서버 기록 삭제".
- [ ] 예전 백업 메뉴·화면 제거(관련 Provider 코드는 원본 보존 용도만 남김).
- [ ] 테스트: 카드 정보, 되살리기 후 휴지통 묶음 제거·서버 기록 유지, 개별 삭제, 구형 기록 제목 입력.

### F9: 디자인·점검·문서

- [ ] `design-improver`: F6~F8 화면.
- [ ] `code-inspector`(sonnet) 전체 점검 → 보고.
- [ ] `flutter test --no-pub test`, `flutter analyze --no-pub lib test`, `git diff --check`.
- [ ] `schedule/trips.md` 상태 문구("앱에는 아직 반영하지 않았다") 갱신, `progress.md`·`progress/2026-12.md`.
- [ ] 실기기 확인(미검증으로 기록): v3 저장값이 있는 기기에서 업데이트 후 이전, 서버 저장·되살리기.

## 순서

0. **시작 조건:** 사용자가 서버 배포를 진행하기로 했을 때 시작한다. 그전까지 v3를 유지한다.
1. B1(서버 먼저 배포해야 앱의 v4 저장이 400이 나지 않음) → D2 승인 시 B2 → B3 점검 → 서버 배포.
2. F0 → F1 → F2 → F3 → F4 → F5 → F6 → F7 → F8 → F9. F5는 F3 뒤 언제든, F7·F8은 F6과 병행 가능(파일 겹치지 않음).
3. 앱 배포는 서버 B1(·B2) 배포 뒤.
