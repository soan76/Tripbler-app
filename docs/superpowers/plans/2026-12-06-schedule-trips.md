# 일정 여행 그룹 구현 계획

> **For agentic workers:** 작업 단위로 서브에이전트를 쓰거나 순서대로 실행한다. 단계는 체크박스(`- [ ]`)로 추적한다.

> **상태: 시작 전 (사용자 결정 2026-12-16).** 기기 저장 형식만 v4로 올리고 서버로 보내는 원문은 v3를 유지한다. 서버 코드와 배포 없이 앱만 바꾼다. 2026-12-10의 "서버 배포 때까지 기기와 서버 모두 v3 유지"를 대신한다. 서버가 v4를 받게 하는 일은 [서버 v4 계획](2026-12-16-schedule-trips-server-v4.md)에서 나중에 한다.

**Goal:** 일정 탭을 여행 카드 목록 → 여행 상세(기존 타임라인) 구조로 바꾸고, 삭제·휴지통·서버 저장·되살리기를 여행 단위로 처리한다.

**Architecture:** 여행은 `ScheduleData.trips`로 일정 저장값 안에 두고, 일정은 `tripId`로 소속을 가진다. 여행과 일정을 한 키에 한 번에 저장하므로 둘이 어긋나지 않는다. 휴지통 항목은 일정 하나가 아니라 "보관 묶음"(한 번의 삭제 × 원래 여행)이다. 서버 기록은 여행 하나당 하나이며 원문은 지금과 같은 `{version:3, items}`이고 여행 제목은 기록 이름(`label`)으로만 보낸다. 이 기기에서 저장한 기록이 어느 여행이었는지는 기기의 `serverLinks`로 기억한다. 화면은 선택된 여행이 없으면 여행 목록, 있으면 기존 타임라인을 보여준다.

**Tech Stack:** Flutter·Riverpod 3, shared_preferences. 서버는 바꾸지 않는다.

**Spec:** `docs/mockups/schedule/trips.md`의 "설계·목업 갱신 (2026-12-06): 여행 그룹"(저장 형식 v4 계약 포함), 목업 `docs/mockups/schedule.html` + `schedule-trips.js`·`schedule-archive.js`·`schedule-records.js`. 데이터 규칙 기준은 `node docs/mockups/schedule-archive.test.cjs`.

## 결정 (사용자 결정 2026-12-16)

| # | 내용 | 결정 |
| --- | --- | --- |
| D1 | 작업 브랜치 | 작업 트리의 변경(세부 일정 바로 삭제, 문서 분리 등)을 먼저 커밋하고 `main`에서 `feature/schedule-trips`를 만든다. 커밋은 시작할 때 사용자에게 범위를 확인하고 한다. |
| D2 | 여러 여행을 한 번에 서버 저장할 때의 한도(만들기 1분 5회·하루 30회) | 서버에 저장하며 지우기는 한 번에 여행 5개까지. 휴지통으로 옮기기는 개수 제한이 없다. |
| D3 | 귀국일 | **여행마다 귀국 일정을 하나씩** 둔다. 같은 여행에서 바꾸면 이전 표시를 끄고 다른 여행의 표시는 유지한다. 이전할 때 기존 귀국 표시를 보존하고, 여행을 지우거나 되살릴 때 귀국 표시도 함께 간다. 여행별 면세 연동과 면세 화면 변경은 다음 단계이며, 기존 면세 기능은 그대로 동작해야 한다(F5). |
| D4 | "읽지 못한 일정이 있어요" 안내의 `확인` | 예전 백업 화면이 없어지므로 이동하지 않고 안내만 닫는다(원본 보존은 그대로). |
| D5 | 일정이 없는 여행을 서버 저장으로 지울 때 | 서버는 빈 원문을 400으로 거절한다. 일정이 있는 여행만 서버에 저장하고 빈 여행은 휴지통으로 옮기며, 확인창에서 알린다. 빈 여행만 골랐으면 `서버에 저장하기`를 끈다. |

## Global Constraints

- 여행 제목: 필수, 1~50 grapheme. 비교 키는 `trim → NFC → 연속 공백 1칸 → 소문자`. 표시는 입력값 유지.
- 보관 위치(휴지통 / 서버)별로 독립적으로 `제목 (n)` 번호를 붙인다. 기준은 `baseTitle`, 50 grapheme 안에서 기준 제목을 잘라 붙이고 다시 검사한다. 사용자 숫자는 지우지 않는다.
- 기기 저장 형식 v4: 루트 `{version:4, trips, items, trashed, serverLinks}`. `trashed[]`는 `{id, sourceTripId, title, baseTitle, tripCreatedAt, trashedAt, items}`. `serverLinks[]`는 `{backupId, tripId, title, baseTitle, tripCreatedAt}`.
- 서버 원문은 v3 그대로: `{version:3, items}`. `trip`·`tripId` 등 새 필드를 넣지 않는다.
- **버전 상수를 나눈다.** `formatVersion`(기기, 4)과 `serverFormatVersion`(서버, 3). 서버 원문의 `version`과 요청의 `schemaVersion`은 둘 다 `serverFormatVersion`을 쓴다. 지금은 둘 다 `formatVersion`을 써서 그대로 4로 올리면 서버 저장이 모두 400이 된다.
- 30일 휴지통 기준은 묶음의 `trashedAt`. 다른 삭제의 묶음은 합치지 않는다(기한이 늘지 않게).
- 되살리기는 **여행 전체만**(휴지통·서버). 휴지통 개별 일정 영구 삭제는 유지. 서버 기록은 되살린 뒤에도 남는다.
- 예전 백업 UI는 없앤다. 읽기 실패 원본 보존 장치는 유지한다.
- ID: 여행·보관 묶음·충돌 일정은 UUID v4. `uuid` 패키지를 더하지 않고 `Random.secure()`로 만드는 작은 함수(`lib/domain/schedule/schedule_ids.dart`)를 쓴다. grapheme 계산은 `characters` 패키지(Flutter SDK가 이미 고정)를 `pubspec.yaml`에 명시해 쓴다.
- 프로젝트 규칙: 파일은 `AGENTS.md`의 "파일 구성"을 따른다(책임별, 코드 400줄은 점검 신호). Dart 변경 파일마다 `dart format` + `flutter analyze --no-pub <경로>`, 테스트는 `flutter test --no-pub <경로>`.
- 로그에 일정 원문·여행 제목·기록 이름을 남기지 않는다.
- 커밋 메시지 끝: 빈 줄 + `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. 커밋·푸시는 사용자가 요청할 때만.

## Review Focus

1. **v3 → v4 이전**: 활성 일정·휴지통·귀국 표시·순서·ID를 잃지 않고 "기존 여행" 하나로 옮긴다. 휴지통은 `trashedAt`별 묶음으로 나뉘고 만료 시각이 그대로다. 저장 실패 시 원본을 덮어쓰지 않고, 한 번 저장에 성공한 뒤에는 여행 ID가 바뀌지 않는다. → F2.
2. **제목 번호 규칙**: 같은 삭제 안의 중복, 50글자 경계(이모지·결합 문자), `아이 (3)` → `아이 (3) (1)`, 재보관 시 번호가 겹치지 않음. 목업 테스트와 같은 표로 Dart 테스트를 만든다. → F1.
3. **서버 저장 실패**: 여러 여행 중 하나라도 서버 저장이 실패하면 일정은 하나도 지우지 않는다. 이미 만든 기록은 서버에 남으므로 안내하고, 다시 시도하면 같은 `requestId`로 보내 기록이 늘지 않는다. → F4.
4. **되살리기 합치기**: 원래 여행이 있으면 합치고(제목 덮어쓰지 않음), 없으면 같은 ID로 재생성, 같은 제목의 다른 여행과 합치지 않음. 일정 ID 충돌은 새 ID, 귀국 표시는 기존 것 우선. → F3.
5. **서버 호환**: 서버로 가는 원문과 `schemaVersion`이 3이고 여행 필드가 섞이지 않는다. 예전 앱이 저장한 기록도 그대로 되살릴 수 있다. → F2·F4.
6. **귀국 일정·면세**: 귀국 표시는 여행마다 하나이고 다른 여행에 영향을 주지 않는다. 귀국 일정이 여러 개여도 면세 귀국일이 다른 여행으로 저절로 바뀌지 않는다. → F3·F5.

---

## 작업 (저장소 루트)

### F0: 준비

- [ ] D1에 따라 브랜치를 만든다.
- [ ] 이번에 기능을 더할 파일 중 400줄을 넘는 것의 책임을 점검한다(2026-12-16 기준): `schedule_timeline.dart`(445), `schedule_server_backup_view.dart`(425), `schedule_draft_provider.dart`(420), `schedule_editor_sheet.dart`(409). 책임이 섞여 있으면 그 파일을 바꾸는 작업에서 나눈다.

### F1: 모델·제목 규칙

**Files:** `lib/models/schedule/schedule_trip.dart`(새), `lib/models/schedule/schedule_data.dart`, `lib/models/schedule/schedule_item.dart`, `lib/domain/schedule/trip_title.dart`(새), `lib/domain/schedule/schedule_ids.dart`(새), `pubspec.yaml`(`characters`)

- [ ] `ScheduleTrip{id, title, baseTitle, createdAt}`.
- [ ] `ScheduleItem`에 `tripId` 추가. 기기 JSON에는 넣고 서버 JSON에서는 뺀다(F2).
- [ ] `TrashedTripGroup{id, sourceTripId, title, baseTitle, tripCreatedAt, trashedAt, items}`가 지금의 `TrashedScheduleItem`을 대신한다.
- [ ] `ScheduleServerLink{backupId, tripId, title, baseTitle, tripCreatedAt}`.
- [ ] `ScheduleData{trips, items, trashed, serverLinks}`.
- [ ] `TripTitle`: `length`(grapheme), `key`, `validate(title, existing, {excludeId})` → 오류 종류(빈 값 / 50자 초과 / 중복), `unique(title, usedTitles, {baseTitle})`.
- [ ] `newUuid()`.
- [ ] 테스트 `test/domain/schedule/trip_title_test.dart`: 목업 테스트의 제목 사례를 그대로 옮김(번호, 50글자 경계, 이모지·결합 문자, 사용자 숫자, 대소문자·NFC·공백).

### F2: 기기 저장 형식 v4·이전

**Files:** `lib/services/schedule/schedule_payload.dart`(v1~v3 읽기와 서버 원문), `schedule_payload_v4.dart`(새, 기기 v4), `schedule_payload_migration.dart`(새, v3 → v4), `schedule_storage_service.dart`, 테스트

- [ ] `formatVersion` 4와 `serverFormatVersion` 3을 나눈다. 버전 비교(`version == formatVersion`일 때 휴지통 읽기 등)가 v3를 손상으로 보지 않게 고친다.
- [ ] 기기용 `encode`/`decode`: v4. v1~v3는 기존 규칙으로 읽은 뒤 이전한다.
- [ ] 이전: 활성 일정이나 휴지통이 있으면 "기존 여행" 하나를 만들고 활성 일정에 `tripId`를 붙인다. 휴지통은 `trashedAt`이 같은 것끼리 묶는다(`sourceTripId`=기존 여행 ID, 번호 규칙 적용). 순서·ID·귀국 표시·만료 시각은 그대로다. 둘 다 없으면 여행 없는 빈 v4.
- [ ] 이전한 값은 불러온 직후 저장하고, 성공해야 확정한다. 저장 전에 v3 원문을 새 키 `schedule.items.v1.before-v4`에 한 번만 남긴다. 기존 자동 백업(`addAuto`)에 넣으면 "읽지 못한 일정" 안내가 뜨므로 쓰지 않는다.
- [ ] 원문을 남기거나 저장하는 데 실패하면 기존 저장값을 그대로 두고 불러오기 실패로 처리한다(편집 막고 `다시 시도`). 확정되지 않은 여행 ID가 다른 곳에 쓰이지 않게 한다.
- [ ] 귀국 표시는 여행마다 하나만 남긴다. 이전한 기존 표시는 "기존 여행"에 그대로 남는다.
- [ ] v4에서 `tripId`가 없거나 없는 여행을 가리키는 일정은 버리지 않고 "기존 여행"에 넣는다. 이때는 바뀐 값으로 보고 기존 원본 보존 규칙을 따른다.
- [ ] 서버용 `encodeForServer(items)`: `tripId`를 빼고 `{version:3, items}`. `decodeServer(raw)`: v1~v3만 읽고 더 높은 버전은 "새 버전 형식".
- [ ] 기기에 남은 예전 백업 원문(v1~v3) 읽기는 계속 된다.
- [ ] 상위 버전(5 이상)·손상 데이터는 기존 정책(원본 보관·쓰기 차단).
- [ ] 테스트: v3(활성 + 휴지통 두 시각 + 귀국 표시) → v4, v2·v1, 빈 값, 휴지통만 있는 값, 원문 보존 실패·저장 실패 시 원본 유지, 이전 뒤 다시 열어도 같은 여행 ID, "읽지 못한 일정" 안내가 뜨지 않음, v4 왕복(여행 둘에 귀국 하나씩), 소속 없는 일정, 서버 원문이 지금의 v3 결과와 문자열까지 같음.

### F3: 일정 Notifier 여행 단위

**Files:** `lib/providers/schedule/schedule_provider.dart`(여행·휴지통 변환 규칙은 `lib/domain/schedule/trip_operations.dart`(새)로 둔다), `schedule_draft_provider.dart`, `lib/domain/schedule/trip_sort.dart`(새), 테스트

- [ ] `createTrip(title, firstItem)`: 제목 검사 후 여행과 첫 일정을 한 번에 저장. 취소하면 아무 것도 남지 않음.
- [ ] `renameTrip(id, title)`: 자기 제외 중복 검사, `title`·`baseTitle` 함께 변경.
- [ ] `add/update/move`는 `tripId` 범위 안에서 동작. 일정 순서는 여행별 배열 순서. 작성 상태(`ScheduleDraftNotifier`)의 기본 날짜도 그 여행의 마지막 일정을 본다.
- [ ] `deleteItems(tripId, ids)`: 한 묶음으로 휴지통(여행은 남김). 여행 상세 전체 삭제가 이것을 쓴다. 세부 일정 하나는 지금처럼 `permanent: true`로 바로 지운다(사용자 결정 2026-12-16, 앱 구현됨).
- [ ] `deleteTrips(ids)`: 여행마다 묶음 하나(빈 여행도 빈 묶음), 여행 제거. 번호는 휴지통 제목 기준.
- [ ] `restoreGroup(groupId)` / `restoreServerTrip(link 또는 새 제목, items)`: 원래 ID 여행이 있으면 합치고, 없으면 같은 ID로 재생성(제목 겹치면 번호). 일정 ID 충돌 → 새 UUID, 삽입 위치 규칙, 귀국 표시는 기존 우선. 휴지통 묶음은 제거.
- [ ] `deleteFromTrash(groupId, {itemId})`, `emptyTrash()`, `purgeExpiredTrash()`(묶음 단위).
- [ ] 귀국 표시는 여행마다 하나(D3). `ScheduleReturn.find`·`keepOne`과 `_apply`의 `keepReturnId`를 `tripId` 범위로 바꾼다. 지금은 저장할 때마다 전체에서 하나만 남기므로 그대로 두면 다른 여행의 표시가 꺼진다.
- [ ] 수정 화면의 "지금 귀국 일정: … 고르면 이 일정으로 바뀌어요" 안내와 "두 번째 일정부터" 조건도 같은 여행 안에서만 본다.
- [ ] 되살릴 때 그 여행에 이미 귀국 일정이 있으면 기존 것을 남기고, 없으면 보관된 귀국 표시를 살린다.
- [ ] 정렬 `TripSort`: 진행 중 → 예정 → 지난 → 일정 없음, 시작일 오름차순 / 종료일 내림차순, 동률은 `createdAt` → id.
- [ ] 알림 재예약은 저장 성공 뒤(기존 규칙 유지).
- [ ] 테스트: 각 동작 + 저장 실패 시 상태 유지 + 정렬 경계(오늘 시작·오늘 끝) + 귀국(같은 여행에서 변경, 다른 여행 유지, 순서 바꾸기·수정 뒤 유지, 여행 삭제·휴지통·서버 되살리기).

### F4: 서버 기록 여행 단위 (서버 계약 변경 없음)

**Files:** `lib/providers/schedule/schedule_server_backup_provider.dart`, `lib/domain/schedule/schedule_record_label.dart`, 서버 백업 화면 호출부, 테스트

- [ ] 요청의 `schemaVersion`을 `serverFormatVersion`(3)으로 바꾼다.
- [ ] 기록 이름: 보관 제목(서버 위치 번호 적용)을 기존 `ScheduleRecordLabel`의 문자 정리와 60 코드 포인트 자르기로 보낸다. 날짜는 붙이지 않는다. 기존 기록 이름은 그대로 표시.
- [ ] 서버 위치 번호: 서버 목록의 `label`과 같은 삭제 안 제목으로 계산.
- [ ] `saveTrips(groups)`: 여행마다 요청 하나를 차례로 보낸다. 최대 5개(D2), 남은 칸은 여행 수 기준으로 먼저 검사한다.
- [ ] 지금 하나뿐인 `_pending`을 여행별로 둔다. 일부만 성공하고 실패하면 성공한 여행은 다시 보내지 않고 `backupId`를 재사용한다. 원문이 바뀌었거나 로그아웃·계정 변경이면 버린다.
- [ ] 모두 성공하면 일정·여행 제거와 `serverLinks` 추가를 **한 번의 기기 저장**으로 한다. 이 저장이 실패하면 일정은 남고, 다시 지우면 같은 기록을 쓴다.
- [ ] 중간에 실패하면 아무것도 지우지 않고 "N개는 서버에 저장됐지만 일정은 지우지 않았어요"와 이유를 알린다. 429는 `Retry-After`를 따른다.
- [ ] 되살리기는 여행 전체만. `serverLinks`에 있으면 원래 여행 ID와 제목으로 합치거나 다시 만든다. 없으면(다른 기기·예전 기록·앱 재설치) 여행 제목을 물어 새 여행을 만들고 그 연결을 저장해, 다시 되살리면 같은 여행에 넣는다. 제목 칸은 기록 이름으로 미리 채운다.
- [ ] 서버 기록을 지우면 그 `serverLinks`도 지운다. 목록에 안 보인다는 이유만으로는 지우지 않는다(다른 계정으로 로그인한 경우).
- [ ] 테스트: 원문·`schemaVersion`이 3, 이름, 5개 초과·칸 부족, 셋 중 둘째 실패 뒤 재시도(기록이 늘지 않음), 기기 저장 실패 뒤 재시도, 오프라인, 연결 있는 되살리기, 연결 없는 되살리기 두 번(같은 여행), 예전 기록(v1~v3).

### F5: 면세 호환 유지 (여행별 연동은 하지 않음)

**Files:** `lib/domain/duty_free/duty_free_return_source.dart`(새), `lib/providers/duty_free/duty_free_provider.dart`, `lib/widgets/duty_free/duty_free_travel_sheet.dart`, 테스트

지금 면세는 목록의 첫 귀국 일정(`ScheduleReturn.find`)을 따른다. 여행별 귀국일이 생기면 목록 순서만으로 다른 여행의 날짜를 따르게 되므로, 고르는 규칙만 바꾼다. 면세 저장 형식과 화면 구성은 바꾸지 않는다.

- [ ] 이미 일정을 따르는 면세 여행: 바뀌기 전 일정에서 면세 귀국일과 날짜가 같은 귀국 일정의 여행을 찾아, 그 여행의 바뀐 귀국 일정을 따른다. 그 여행에 귀국 일정이 없어지면 지금처럼 마지막 날짜를 두고 직접 고르기로 바꾼다. 다른 여행으로 넘어가지 않는다.
- [ ] 앱을 켰을 때: 날짜가 같은 귀국 일정이 있으면 계속 따른다. 없고 귀국 일정이 하나뿐이면 지금처럼 그 일정을 따른다. 없고 여러 개면 날짜를 유지하고 직접 고르기로 바꾼다.
- [ ] 새 면세 여행의 기본값: 오늘 이후 가장 가까운 귀국 일정. 없으면 가장 최근에 지난 귀국 일정을 보이되, 지금처럼 자동으로 고르지 않는다.
- [ ] 테스트: 귀국 일정 하나일 때 기존 면세 테스트 그대로 통과, 다른 여행의 귀국 추가·변경·삭제가 면세 귀국일을 바꾸지 않음, 따르던 여행의 날짜 변경 반영, 따르던 여행 삭제 시 날짜 유지, 귀국 다음 날에도 다른 여행으로 넘어가지 않고 "여행을 마쳤나요?"가 뜸.

다음 단계(이번에 하지 않음): `DutyFreeTravel.tripId`와 면세 시트에서 여행 고르기.

### F6: 여행 목록·새 여행·상세 화면

**Files:** `lib/screens/schedule_screen.dart`, `lib/widgets/schedule/trip_list.dart`·`trip_card.dart`·`trip_title_field.dart`·`new_trip_sheet.dart`(새), `lib/widgets/navigation/app_top_bar.dart`, `schedule_editor_sheet.dart`, 테스트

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
- [ ] 세부 일정 하나의 확인창은 이미 구현했다(`confirmScheduleImpact`). 나머지 둘만 만든다.
- [ ] 서버 저장을 켰을 때 6개 이상이면 "서버에는 한 번에 5개까지 저장할 수 있어요"로 막고, 빈 여행은 D5대로 안내한다.
- [ ] `서버에 저장하기`(기본 꺼짐), 칸 부족 시 비활성 + "선택한 여행을 저장할 공간이 부족해요", 로그아웃·미동의 문구는 기존 규칙.
- [ ] 버튼: "휴지통으로 옮기기" / "서버에 저장하고 지우기".
- [ ] 테스트: 세 변형 문구, 칸 부족, 실패 시 아무 것도 안 지움.

### F8: 보관함

**Files:** `lib/screens/schedule_backup_screen.dart`, `schedule_backup_detail_screen.dart`, `lib/widgets/schedule/schedule_server_backup_view.dart`(카드·선택을 나눔), 휴지통 뷰, 테스트

- [ ] 휴지통 탭 "휴지통 · 일정 N개": 묶음 카드(제목, 일정 수, 남은 날, 지운 날짜) → 상세(일정 목록, 일정별 삭제, "여행 전체 되살리기", 묶음 삭제). 비우기 유지.
- [ ] 서버 저장 탭: 기록 카드(기록 이름, 일정 수, 저장 시각). 서버 목록에는 기간이 없으므로 기간은 원문을 받는 상세에서 보인다. 길게 누르기 + 선택 버튼으로 선택 삭제(기존 일괄 삭제 API). 상세에서 "여행 전체 되살리기"(연결이 없으면 제목 입력), "서버 기록 삭제".
- [ ] 예전 백업 메뉴·화면 제거(관련 Provider 코드는 원본 보존 용도만 남김).
- [ ] 테스트: 카드 정보, 되살리기 후 휴지통 묶음 제거·서버 기록 유지, 개별 삭제, 연결 없는 기록의 제목 입력.

### F9: 디자인·점검·문서

- [ ] `design-improver`: F6~F8 화면.
- [ ] `code-inspector`(sonnet) 전체 점검 → 보고.
- [ ] `flutter test --no-pub test`, `flutter analyze --no-pub lib test`, `git diff --check`.
- [ ] `schedule/trips.md` 상태 문구("앱에는 아직 반영하지 않았다") 갱신, `progress.md`·`progress/2026-12.md`.
- [ ] 실기기 확인(미검증으로 기록): v3 저장값이 있는 기기에서 업데이트 후 이전, 서버 저장·되살리기.
- [ ] 출시 안내: v4로 저장한 뒤 이전 버전 앱으로 되돌리면 일정을 읽지 못한다.

## 순서

1. D1대로 커밋하고 브랜치를 만든다.
2. F0 → F1 → F2 → F3 → F4 → F5 → F6 → F7 → F8 → F9. F7·F8은 F6과 함께 할 수 있다(파일이 겹치지 않음).
3. 서버 배포를 기다리지 않는다. F2부터 F8까지 끝나기 전의 중간 상태는 배포하지 않는다(저장 형식만 v4로 바뀌고 여행을 쓸 화면이 없는 것을 막기 위해).
