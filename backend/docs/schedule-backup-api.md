# 일정 서버 백업 API

작성: 2026-12-03 · 상태: **서버 구현(2026-12-03, 커밋 안 함). 결정은 8절, 키 운영은 9절** · 앱 쪽 화면·상태는 `../../docs/mockups/schedule.md` 4-1절. 코드: `com.tripbler.backend.schedule`.

일정 앱이 만든 일정 저장값(`SchedulePayload`, 지금 버전 3)을 로그인한 계정의 서버에 최대 50개까지 보관하고, 다른 기기에서 내려받아 되살릴 수 있게 한다. 서버는 일정 내용을 해석해 쓰지 않는다. 보관·목록·내려받기·삭제만 한다. 되살리기(어떤 일정을 고를지, id 겹침)는 앱이 기기 백업과 같은 규칙(`ScheduleBackupRules`)으로 한다.

## 1. 엔드포인트

모두 **로그인 필요**(기존 JWT 액세스 토큰, `Authorization: Bearer`). 사용자는 JWT `sub`(사용자 id)로 정한다. 요청에 사용자 id를 받지 않는다. 모든 조회·삭제는 `user_id = sub` 조건을 함께 건다.

| 메서드·경로 | 하는 일 | 성공 |
| --- | --- | --- |
| `GET /api/v1/schedule-backups/consent` | 서버 백업 동의 여부 | 200 |
| `PUT /api/v1/schedule-backups/consent` | 동의 기록(처음 백업 전) | 200 |
| `DELETE /api/v1/schedule-backups/consent` | 동의 철회 = 그 계정의 서버 백업 **모두 삭제** + 동의 기록 삭제 | 204 |
| `GET /api/v1/schedule-backups` | 백업 목록(메타데이터만, 새 것부터) | 200 |
| `POST /api/v1/schedule-backups` | 백업 만들기(50개가 차 있으면 409) | 201 |
| `GET /api/v1/schedule-backups/{backupId}` | 백업 하나 내려받기(원문 포함) | 200 |
| `DELETE /api/v1/schedule-backups/{backupId}` | 백업 하나 삭제 | 204 |
| `POST /api/v1/schedule-backups/delete` | 고른 백업 여러 개 삭제(1~50개) | 200 |

- `backupId`는 서버가 만든 UUID다(순번 id를 드러내지 않음).
- 다른 사용자의 `backupId`, 없는 id, 형식이 틀린 id는 모두 **404 `SCHEDULE_BACKUP_NOT_FOUND`**로 같게 답한다(존재 여부를 드러내지 않음). 여러 개 삭제는 예외로, 없는 id·다른 사용자 id를 404 없이 조용히 건너뛴다(1-6).

### 1-1. 동의

```text
GET  → 200 { "consented": true, "consentVersion": 1, "consentedAt": "2026-12-03T10:00:00Z" }
       200 { "consented": false, "consentVersion": null, "consentedAt": null }
PUT  { "consentVersion": 1 }  → 200 (위와 같은 형식)
```

- `consentVersion`은 동의 문구의 버전이다. 서버가 아는 현재 버전(`ScheduleBackupPolicy.CURRENT_CONSENT_VERSION`, 처음 1)보다 낮으면 `consented: false`로 답한다(문구가 바뀌면 다시 동의받음). 다른 값이면 400 `INVALID_CONSENT_VERSION`. 빠지면 400 `INVALID_REQUEST`.
- 동의 문구 자체는 앱에 있다. 서버는 버전과 시각만 기록한다.

### 1-2. 목록

```text
GET /api/v1/schedule-backups
200 {
  "maxBackups": 50,
  "maxPayloadBytes": 524288,
  "backups": [
    { "backupId": "4f0c…", "createdAt": "2026-12-03T10:00:00Z", "schemaVersion": 2,
      "itemCount": 12, "archivedCount": 1, "sizeBytes": 8123, "deviceLabel": "Android",
      "label": "오사카 · 3/2~3/5" }
  ]
}
```

- 원문은 넣지 않는다. `itemCount`·`archivedCount`는 만들 때 서버가 센 값이다.
- `label`은 만들 때 받은 기록 이름을 복호화한 값이다. 이름 없이 만든 기록(예전 기록 포함)은 null이다. 이름 복호화만 실패하면(키 번호 없음, 키 설정 없음, 암호문 손상) 그 항목의 `label`만 null로 주고 목록은 성공한다(내려받기의 500과 다름).
- 목록은 원문 암호문·nonce를 읽지 않고 목록 열과 이름 열 3개만 읽는다(`ScheduleBackupRepository.findListRowsByUserId`, 최대 50개 × 원문 512 KiB를 요청마다 읽지 않게).
- 동의하지 않았어도 목록은 답한다(철회 뒤 빈 목록 확인용). 만들기만 동의가 필요하다.

### 1-3. 만들기

```text
POST /api/v1/schedule-backups
{ "requestId": "8d3e…(UUID, 앱이 만듦)", "schemaVersion": 2,
  "payload": "{\"version\":2,\"items\":[…],\"archived\":[…]}", "deviceLabel": "Android",
  "label": "오사카 · 3/2~3/5" }
201 { "backup": { …목록 항목과 같음… }, "replacedBackupId": null }
```

- `payload`는 앱의 `SchedulePayload.encode` 결과 **문자열 그대로**다. 서버는 다시 직렬화하지 않고 받은 바이트 그대로 암호화해 보관하고, 내려받기에서 같은 문자열을 돌려준다(앱이 "마지막 백업과 같음"을 문자열 비교로 판단).
- 서버 검사(검사만 하고 내용은 바꾸지 않음):
  - `payload` UTF-8 크기 ≤ `maxPayloadBytes`(512 KiB) → 넘으면 413 `SCHEDULE_BACKUP_TOO_LARGE`.
  - JSON 객체이고, 정수 `version`이 `schemaVersion`과 같으며, `items` 배열이 있고 `archived`가 있으면 배열 → 아니면 400 `INVALID_SCHEDULE_BACKUP`.
  - `schemaVersion`은 1 이상, 서버가 아는 최대(`ScheduleBackupPolicy.MAX_SCHEMA_VERSION`, 지금 3) 이하 → 아니면 400 `UNSUPPORTED_SCHEDULE_BACKUP_VERSION`(앱이 서버보다 새 형식을 보내는 경우. 앱 형식을 올릴 때 이 상수도 함께 올린다).
  - `items` + `archived` 개수 ≤ 1000 → 넘으면 413 `SCHEDULE_BACKUP_TOO_LARGE`.
  - 빈 백업(`items`·`archived` 모두 0개) → 400 `INVALID_SCHEDULE_BACKUP`(앱도 막음).
  - 항목 하나하나의 필드는 검사하지 않는다(앱이 읽을 때 형식이 틀린 항목을 버리는 규칙이 이미 있다).
  - `deviceLabel`은 선택, `Android`·`iOS` 둘 중 하나만 받는다(그 밖의 값은 400. 기기 이름·모델 등 식별 정보는 받지 않음).
  - `label`(기록 이름)은 선택. 빠지거나 null이면 이름 없이 만든다. 있으면 문자열이고, 코드 포인트 1~60개(이모지 하나도 1자, `ScheduleBackupPolicy.MAX_LABEL_CODE_POINTS`)이며, 다음 문자가 하나도 없고 보이는 글자가 하나 이상 있어야 한다 → 아니면 400 `INVALID_SCHEDULE_BACKUP`.
    - 거절하는 문자: 짝 없는 서로게이트(UTF-8로 바꾸면 `?`가 되어 저장 값이 달라짐), 제어 문자(Cc: 줄바꿈·탭·NUL 등), 줄·문단 구분 문자(U+2028·U+2029).
    - 그 밖의 문자는 받는다: 서식 문자(Cf: ZWJ U+200D, ZWNJ U+200C, 방향 표시 U+200F·U+202E·U+2066 등, 태그 문자, U+FEFF), 결합 문자, 변형 선택자, Java 17이 아직 모르는(Cn) 새 이모지. 이름은 앱이 일정 제목·장소 이름으로 만들고 본인에게만 보이므로, 정상 이름(이모지 조합, 페르시아어·아랍어·히브리어 등)이 400으로 서버 저장 전체를 실패시키지 않게 한다(2026-12-05 완화). ZWJ·태그의 위치는 보지 않는다.
    - 보이는 글자가 없는 이름: 공백류(`Character.isWhitespace`·`isSpaceChar`: 일반 공백, NBSP, U+3000 등)·제어(Cc)·서식 문자(Cf)·결합 표시(Mn·Me: U+0301, U+FE0F 등)·빈칸으로 보이는 채움 문자(U+115F, U+1160, U+3164, U+FFA0, U+2800)만으로 된 이름. 이 밖의 코드 포인트(미할당 Cn·사용 영역 Co 포함)가 하나라도 있으면 보이는 이름으로 본다.
    - 길이는 먼저 UTF-16 단위 120(상한 60의 2배)을 넘는지, 다음에 코드 포인트 수를 보고 그 뒤에 문자를 하나씩 본다(긴 이름으로 배열을 만들지 않음).
    - 남는 제한: 결합 문자를 많이 쌓은 이름(예: 글자 하나에 결합 표시 59개)은 서버에서 막지 않는다. 앱이 보내기 전에 줄인다.
    - 숫자·true 같은 값을 문자열로 바꿔 받지 않는다. 앞뒤 공백을 다듬지 않고 받은 그대로 암호화해 저장한다(4-1).
  - 본문 전체는 1 MiB까지만 읽는다(넘으면 413, `ScheduleBackupRequestReader`). payload가 JSON 문자열로 한 번 더 감싸져 이스케이프되므로 512 KiB보다 넉넉히 둔다. `requestId`·`schemaVersion`·`payload`가 빠지거나 본문이 JSON이 아니면 400 `INVALID_SCHEDULE_BACKUP`.
  - 본문은 15초(`schedule-backup.create.body-read-timeout-ms`) 안에 다 받아야 한다. 넘으면 408 `SCHEDULE_BACKUP_UPLOAD_TIMEOUT`(3절).
  - `Content-Length` 헤더가 꼭 있어야 한다. 없으면(chunked 등) 본문을 읽지 않고 411 `SCHEDULE_BACKUP_LENGTH_REQUIRED`(3절). `Content-Length`와 `Transfer-Encoding: chunked`가 함께 오면 Tomcat이 `Content-Length`를 지우므로 이것도 411이다.
  - 동시 처리 자리와 호출 한도는 본문을 읽기 전에 확인한다. 순서: 본문 길이 헤더(411) → 사용자별 동시 처리 자리(429) → 서버 전체 동시 처리 자리(429) → 사용자 한도(429) → 본문(413·400·408) → 키 설정(503) → 동의(403) → 같은 `requestId` → 개수 확인(50개면 409) → payload 검사 → 저장. 자리가 없어 거절하면 사용자 한도를 쓰지 않는다. 길이 헤더는 헤더만 보고 판단하므로 자리·한도보다 먼저 확인해, 411로 거절할 때 자리를 잡거나 한도를 쓰지 않는다.
  - payload 검사는 스트리밍 파서로 최상위 키만 읽는다(트리를 만들지 않음). 키가 겹치면 마지막 값을 보고, 루트 뒤에 다른 값이 있으면 400이다.
- 동의 기록이 없거나 옛 버전이면 403 `SCHEDULE_BACKUP_CONSENT_REQUIRED`.
- **개수**: 계정마다 최대 `maxBackups`(50)개(2026-12-05 변경, 예전에는 3개를 넘으면 가장 오래된 것을 교체). 이미 50개면 409 `SCHEDULE_BACKUP_LIMIT_REACHED`이고 아무것도 지우지 않는다. 사용자가 직접 지워야 새로 만들 수 있다. `replacedBackupId`는 호환을 위해 필드만 두고 늘 null이다.
- **동시 요청**: 같은 계정의 만들기·하나 삭제·여러 개 삭제·동의 철회는 그 계정의 동의 행에 잠금(`SELECT … FOR UPDATE`)을 걸고 처리해, 두 기기에서 동시에 만들어도 50개를 넘지 않는다(만들기는 동의가 있어야 하므로 동의 행이 늘 있다).
- **중복 요청**: 응답이 늦어 앱이 같은 `requestId`로 다시 보내면 새로 만들지 않고 이미 만든 백업을 200으로 돌려준다(50개가 차 있어도 409 없이 돌려준다, `replacedBackupId`는 null). 본문이 달라도 처음 것을 돌려준다(`label`도 처음 저장한 이름). `requestId`는 계정 안에서만 유일하다. 그 백업이 이미 지워져 없으면 새로 만든다.

### 1-4. 내려받기

```text
GET /api/v1/schedule-backups/{backupId}
200 { "backup": { …목록 항목… }, "payload": "{\"version\":2,…}" }
```

- 응답에 `Cache-Control: no-store`를 붙인다(개인정보, 중간 캐시 금지). 목록도 같다.
- 복호화가 실패하면(키 누락·손상) 일반 서버 오류 대신 500 `SCHEDULE_BACKUP_UNREADABLE`로 답하고 그 백업은 지우지 않는다. 로그에는 backupId와 오류 종류만 남긴다.

### 1-5. 삭제

- 하나 삭제: 204. 없으면 404. 만들기의 개수 확인과 어긋나지 않도록 동의 행 잠금으로 줄 세운 뒤 `user_id`·`public_id` 조건 쿼리로 지운다(지운 행이 0이면 404). 동의 행이 없으면 백업도 없으므로(철회 때 모두 지움) 그대로 404다.
- 전체 삭제는 따로 두지 않는다. 앱의 선택 삭제·전체 선택 삭제는 동의 철회(`DELETE …/consent`)가 아니라 여러 개 삭제(1-6)를 한 번 부른다(하나씩 지우면 삭제 한도 1분 20회에 걸림). 동의 철회는 설정의 별도 동작이다.

### 1-6. 여러 개 삭제

```text
POST /api/v1/schedule-backups/delete
{ "backupIds": ["4f0c2a6e-3b8d-4c1a-9e57-1f2d3c4b5a69", "8d3e1b2c-…"] }

200 { "deletedIds": ["4f0c2a6e-3b8d-4c1a-9e57-1f2d3c4b5a69"] }
```

- 본문 검증(`ScheduleBackupRequestReader.readBackupIds`): `backupIds`가 배열이고 1~50개, 모두 UUID 형식(8-4-4-4-12 16진수) 문자열, 중복 없음(UUID로 바꿔 비교하므로 대소문자만 달라도 중복). 없음·null·배열 아님·문자열 아닌 항목을 포함해 어기면 400 `INVALID_SCHEDULE_BACKUP`. 본문은 만들기와 같은 방식으로 읽되 한도는 16 KiB다(`Content-Length` 없으면 411, 넘으면 413, 15초 넘으면 408).
- 처리: "삭제·동의 변경" 한도 1회 → 동의 행 잠금(`findForUpdate`, 동의가 없어도 진행, 하나 삭제와 같음) → `user_id`와 `public_id IN (…)` 조건으로 내 기록 중 고른 id만 조회(id만 읽고 암호문은 읽지 않음) → 같은 조건(`user_id` 포함)의 삭제 쿼리로 지움.
- **없는 id·다른 사용자 id는 조용히 건너뜀**: 404를 내지 않고 `deletedIds`에도 넣지 않는다(존재 여부를 알리지 않음). 하나도 지우지 않아도 200과 빈 `deletedIds`다.
- `deletedIds`는 실제로 지운 내 기록 id만, 요청 순서대로 준다. 앱은 고른 것 중 응답에 없는 id(이미 지워짐)도 목록에서 뺀다.
- 본문을 먼저 검증한 뒤 한도를 센다(틀린 본문은 한도를 쓰지 않음, 본문이 16 KiB 이하라 먼저 읽어도 부담이 작다).
- 응답에 `Cache-Control: no-store`. 로그에는 사용자 id와 요청·삭제 개수만 남기고 id 목록·이름은 남기지 않는다.

## 2. 오류

`ErrorResponse`(`timestamp`, `status`, `code`, `message`, `path`) 형식. 메시지에 일정 내용·backupId 외의 개인정보를 넣지 않는다.

| 상태 | 코드 | 언제 |
| --- | --- | --- |
| 400 | `INVALID_SCHEDULE_BACKUP` | 요청 본문 검증 실패, payload가 JSON 아님·형식 틀림·빈 백업, 여러 개 삭제의 `backupIds` 틀림(0개·51개 이상·중복·UUID 아님·배열 아님) |
| 400 | `UNSUPPORTED_SCHEDULE_BACKUP_VERSION` | `schemaVersion`이 서버가 아는 범위 밖 |
| 400 | `INVALID_CONSENT_VERSION` | 모르는 동의 버전 |
| 401 | (Spring Security) | 토큰 없음·만료. 앱은 기존처럼 재발급 후 한 번 다시 시도 |
| 403 | `SCHEDULE_BACKUP_CONSENT_REQUIRED` | 동의 없이 만들기 |
| 409 | `SCHEDULE_BACKUP_LIMIT_REACHED` | 이미 50개가 있어 만들 수 없음. 앱은 사용자가 기록을 지우게 안내한다 |
| 404 | `SCHEDULE_BACKUP_NOT_FOUND` | 없음·남의 것·id 형식 틀림 |
| 408 | `SCHEDULE_BACKUP_UPLOAD_TIMEOUT` | 만들기·여러 개 삭제 요청 본문을 15초 안에 다 받지 못함(느린 연결). 앱은 모르는 code라 일반 실패로 보이며 다시 시도하면 된다 |
| 411 | `SCHEDULE_BACKUP_LENGTH_REQUIRED` | 만들기·여러 개 삭제 요청에 `Content-Length`가 없음(chunked 본문). 앱은 늘 `Content-Length`를 보내므로 정상 사용에서는 나오지 않는다. 앱에는 모르는 code라 일반 실패로 보인다 |
| 413 | `SCHEDULE_BACKUP_TOO_LARGE` | 원문 512 KiB 또는 1000개 초과, 요청 본문 1 MiB 초과(여러 개 삭제는 16 KiB 초과) |
| 429 | `TOO_MANY_REQUESTS` | 아래 한도, 또는 동시 만들기 자리 없음(같은 계정의 만들기가 이미 처리 중이거나 서버 전체 자리 없음, `Retry-After: 1`). `Retry-After` 초 |
| 500 | `SCHEDULE_BACKUP_UNREADABLE` | 저장된 백업을 복호화하지 못함 |
| 503 | `SCHEDULE_BACKUP_UNAVAILABLE` | 서버에 암호화 키가 설정되지 않음(다른 기능은 정상 동작) |

## 3. 호출 한도 (초기값, 사용자별, 키는 JWT `sub`)

기존 `AuthRateLimiter`(서버 메모리, 한 대 기준)에 묶음을 더한다.

| 묶음 | 한도 |
| --- | --- |
| 만들기 | 1분 5회, 하루 30회 |
| 목록·내려받기 | 1분 60회 |
| 삭제·동의 변경 | 1분 20회 (여러 개 삭제는 고른 개수와 상관없이 묶음 1회) |

- 만들기 하루 30회 × 512 KiB여도 계정당 보관은 50개라 저장 용량은 계정당 최대 약 25 MiB다.
- 한도 검사는 본문 해석·복호화 전에 한다. 예외: 여러 개 삭제는 16 KiB 이하 본문을 먼저 검증한 뒤 센다(1-6).
- **동시 만들기 자리**: 서버 전체 기본 4개(`schedule-backup.create.max-concurrent`), 사용자별 기본 1개(`schedule-backup.create.max-concurrent-per-user`). 만들기 하나가 최대 1 MiB 본문과 사본(문자열, UTF-8 바이트, 암호문)을 메모리에 올리므로 여러 계정이 동시에 보내도 메모리 사용을 묶고, 계정 하나가 전체 자리를 모두 차지하지 못하게 한다(사진 번역 `PhotoTranslationSlots`와 같은 구조). 사용자 자리를 먼저 잡고, 둘 중 하나라도 없으면 아무것도 잡지 않고 기다리지 않고 429 `TOO_MANY_REQUESTS`, `Retry-After: 1`. 503 `SCHEDULE_BACKUP_UNAVAILABLE`은 "키 설정 없음"(운영 문제)이라 앱이 다른 안내를 하므로 쓰지 않는다. 자리는 본문 읽기부터 저장까지 잡고, 성공·실패 모두 돌려준다(`ScheduleBackupCreateSlots`). 서버 한 대 기준이다.
- **본문 읽기 시간 상한**: 자리를 쥔 채 본문을 읽으므로, 1바이트씩 느리게 보내 자리를 오래 붙잡지 못하게 본문 읽기 전체에 15초 상한을 둔다(`schedule-backup.create.body-read-timeout-ms`, 앱 요청 시간 제한 15초와 같음). 8 KiB씩 읽으며 읽을 때마다 지난 시간을 확인해 넘으면 408 `SCHEDULE_BACKUP_UPLOAD_TIMEOUT`으로 끊고 자리를 돌려준다. 400 `INVALID_SCHEDULE_BACKUP`(본문 형식 틀림)과 다른 원인(느린 연결, 다시 시도하면 됨)이라 따로 둔다.
  - **`Content-Length` 필수**: 아래 "최대 약 35초"는 `Content-Length` 본문을 전제로 한다. chunked 본문은 Tomcat이 chunk 머리(크기, 확장 `;...`, 끝 trailer)를 해석하는 동안 앱의 `read()`가 돌아오지 않고, 그 사이 1바이트씩 오면 소켓 읽기 시간 제한도 읽을 때마다 다시 시작돼 끊기지 않는다(보안 점검에서 로컬 Tomcat 11.0.22, connection-timeout 3초로 `read()` 한 번이 12초 막힘을 재현). 그래서 길이를 알리지 않은 만들기 요청은 자리를 잡기 전에 411로 거절한다(`ScheduleBackupRequestReader.requireDeclaredLength`).
  - 한계: 확인은 읽기 한 번이 끝날 때 하므로, 데이터가 오지 않아 멈춘 읽기 하나는 Tomcat 소켓 읽기 시간 제한까지 기다린다. 이를 줄이려고 `server.tomcat.connection-timeout`을 20초로 둔다(기본 60초, 모든 엔드포인트에 적용, 읽기 한 번 단위라 바이트가 계속 오면 끊지 않음, keep-alive 유휴 연결도 20초 뒤 닫힘). 그래서 요청 하나가 자리를 쥐는 시간은 최대 약 35초(15초 + 20초)이고, 계정 하나는 자리 하나만 쥘 수 있다. 계정 여러 개로 전체 자리를 채우는 것은 이 방법으로 막지 못한다(만들기 1분 5회·하루 30회 한도가 횟수를 묶음).
  - **응답 뒤 본문 버리기(swallow)는 시간 제한이 없다**: 본문을 다 읽지 않고 응답하면(408·411·413·429, 로그인 전 401 등 이 엔드포인트만이 아니라 서버의 모든 본문 있는 요청) Tomcat이 응답을 보낸 뒤 남은 본문(`server.tomcat.max-swallow-size`, 기본 2 MB까지)을 같은 작업 스레드로 끝까지 읽어 버린다. 읽기 한 번마다 `connection-timeout`이 다시 시작되므로 바이트가 조금씩 계속 오면 끝나지 않는다. 만들기 자리는 이미 돌려준 뒤(411은 처음부터 잡지 않음)지만 Tomcat 작업 스레드를 붙잡는다. 로컬 실측(실제 Spring 앱 구성, 작업 스레드 1개, 1.5초마다 1바이트): 401·413·408·411 모두 응답은 바로 왔지만 다른 요청이 약 35초(보낸 15초 + 마지막 바이트 뒤 `connection-timeout` 20초) 막혔다.
  - `max-swallow-size=0`(버리지 않고 바로 연결 닫기)은 적용하지 않았다. 위 막힘은 풀리지만(같은 실측에서 0.2~1.3초), 아직 본문을 보내는 클라이언트가 응답 대신 연결 끊김을 받는다. 앱과 같은 `dart:io` HttpClient로 1 MB 이상 본문을 보내면 401·413·415가 모두 `SocketException: Write failed`가 됐다(100 KB 본문은 정상). 로그인 만료 401로 토큰을 다시 받는 흐름도 깨진다. 기본값(2 MB)에서도 남은 본문이 2 MB를 넘으면 같은 끊김이 이미 생긴다(5 MB 사진 401·429). 그래서 운영에서는 리버스 프록시의 본문 버퍼링으로 막는다([deployment-proxy.md](deployment-proxy.md)). chunked 본문은 0으로도 chunk 머리를 1바이트씩 보내면 막지 못했다.
  - 운영 제안(미적용): 리버스 프록시를 두면 요청 본문을 프록시에서 다 받은 뒤 넘기게(본문 버퍼링) 하면 느린 본문이 Tomcat 작업 스레드까지 오지 않는다. 프록시가 본문을 chunked로 바꿔 넘기면 만들기가 모두 411이 되므로 `Content-Length`를 유지하게 설정한다.

## 4. 저장 (PostgreSQL)

```text
schedule_backups
  id                bigint PK (내부용)
  public_id         uuid  UNIQUE NOT NULL         (API의 backupId)
  user_id           bigint NOT NULL FK users(id)
  request_id        uuid  NOT NULL                (UNIQUE (user_id, request_id))
  created_at        timestamptz NOT NULL           (INDEX (user_id, created_at))
  schema_version    int   NOT NULL
  item_count        int   NOT NULL
  archived_count    int   NOT NULL
  size_bytes        int   NOT NULL                 (평문 UTF-8 크기)
  device_label      varchar(30) NULL
  key_version       int   NOT NULL                 (암호화 키 번호)
  nonce             bytea NOT NULL                 (12바이트)
  ciphertext        bytea NOT NULL                 (AES-256-GCM 암호문 + 태그)
  label_key_version int   NULL                     (기록 이름 암호화 키 번호. 이름 없으면 세 열 모두 NULL)
  label_nonce       bytea NULL                     (12바이트)
  label_ciphertext  bytea NULL                     (기록 이름 AES-256-GCM 암호문 + 태그)

schedule_backup_consents
  user_id           bigint PK FK users(id)
  consent_version   int   NOT NULL
  consented_at      timestamptz NOT NULL
```

- 테이블은 지금처럼 `ddl-auto=update`로 만든다(마이그레이션 도구 없음). 운영 반영 전 생성 SQL을 확인한다.
- 평문으로 두는 것은 개수·크기·시각·형식 버전·기기 종류뿐이다. 제목·날짜·장소·메모·좌표와 기록 이름(`label`)은 암호문 안에만 있다.
- `label_*` 세 열은 2026-12-05에 더했다. 예전 행이 있으므로 NULL을 허용하고 `ddl-auto=update`가 열을 더한다(예전 행은 이름 없음 = null).
- 원문의 해시를 따로 저장하지 않는다(내용 추측에 쓰일 수 있음). "마지막 백업과 같음"은 앱이 최신 백업을 내려받아 비교한다.

### 4-1. 암호화 (사용자 결정 2026-12-03: 서버 키 AES-256-GCM)

- **애플리케이션 계층 AES-256-GCM**. 키는 환경 변수 `SCHEDULE_BACKUP_ENCRYPTION_KEYS`(예: `1:<base64 32바이트>`, 여러 개면 쉼표)와 `SCHEDULE_BACKUP_ACTIVE_KEY_VERSION`으로 받는다(`application.properties`의 `schedule-backup.encryption.*`가 이 환경 변수를 읽는다). 저장소·로그에 키 값을 두지 않는다.
- 백업마다 새 12바이트 난수 nonce. AAD는 `user_id`와 `public_id`라서 다른 사용자 행으로 암호문을 옮겨 붙이면 복호화가 실패한다.
- **기록 이름(`label`)도 같은 키, 다른 AAD**: 원문과 같은 현재 키·키 번호로, 새 nonce를 써서 따로 암호화한다. AAD 접두사가 원문(`tripbler.schedule-backup.v1:`)과 다르게 `schedule-backup-label:` + `user_id` + `:` + `public_id`라서, 이름 암호문을 원문 열로(또는 반대로) 옮겨 붙이거나 다른 사용자·다른 기록으로 옮기면 복호화가 실패한다. 이름 복호화 실패는 오류로 올리지 않고 null로 답한다(1-2). 키 교체 때 이름도 `label_key_version`의 키로 읽으므로, 예전 키를 지우면 그 키로 만든 기록은 이름도 null이 된다.
- 키 번호(`key_version`)를 백업마다 저장한다. 키 교체: 새 키로 쓰고, 예전 키는 읽기용으로 남긴다(절차는 9절). 예전 키로 된 백업이 모두 사라지면 예전 키를 지운다. 기록은 사용자가 지울 때까지 남으므로 예전 키를 오래 유지해야 할 수 있다.
- 키가 설정되지 않았거나 형식이 틀리면(32바이트 아님, base64 아님, 번호 겹침, 현재 번호의 키 없음) 서버는 뜨지만 만들기·내려받기는 503이다. 시작 로그에 WARN(없음)·ERROR(틀림)를 남기며 키 값은 적지 않는다. 목록·삭제·동의는 키 없이도 된다(이때 목록의 `label`은 모두 null).
- 테스트는 테스트 전용 고정 키를 쓴다.
- 이 방식은 DB 덤프·백업 파일 유출을 막는다. 서버 자체(키를 가진 프로세스)가 뚫리면 막지 못한다. 그것까지 막으려면 종단 간 암호화(앱이 사용자 비밀로 암호화)가 필요하지만, 소셜 로그인은 비밀번호가 없고 비밀을 잃으면 백업도 잃어 이번 범위에서는 하지 않는다(8절).

## 5. 보관 기간과 삭제

- 백업은 사용자가 지우거나, 동의를 철회하거나, 탈퇴할 때만 지운다. 따로 기한은 없다(사용자 결정 2026-12-03).
- **탈퇴**: `AccountDeletionService.deleteAccount`가 사용자 행을 지우기 전에 같은 트랜잭션에서 `schedule_backups`·`schedule_backup_consents`의 그 사용자 행을 지운다(FK 때문에 먼저). 테스트로 확인한다.
- 지운 행은 DB에서 바로 지운다(논리 삭제 없음). DB 자체 백업에 남는 기간은 운영 DB 백업 정책을 따르며, 개인정보 처리방침에 적는다(앱 밖 작업).

## 6. 로그·보안

- payload, 일정 제목·메모·장소, 기록 이름(`label`, 평문·암호문 모두), 복호화한 값을 로그·예외 메시지에 남기지 않는다. 이름 복호화 실패는 목록마다 생길 수 있어 WARN 없이 DEBUG로 오류 종류만 남긴다(`ScheduleBackupCipher.decryptLabel`). `spring.jpa.show-sql=true`는 바인딩 값을 찍지 않지만 바인딩 TRACE 로그를 켜지 않는다(암호문만 들어가므로 켜도 평문은 없다).
- 요청 본문 크기는 한도+1바이트까지만, 시간은 15초 안에서만 읽어 제한한다(1 MiB, 일반 `@RequestBody` 대신 `ScheduleBackupRequestReader`, 3절).
- `SecurityConfig`에서 `/api/v1/schedule-backups`, `/api/v1/schedule-backups/**`를 인증 필요로 지정했다(기본 규칙은 `permitAll`이라 명시가 필요).
- 구현 뒤 `security-reviewer` 점검 대상: 다른 사용자 접근(IDOR, 여러 개 삭제의 소유권 조건 포함), 키 처리, 로그 노출, 크기 제한, 탈퇴 삭제.

## 7. 구조

`com.tripbler.backend.schedule`: `controller/ScheduleBackupController`, `controller/ScheduleBackupRequestReader`(본문 크기·시간 제한, 해석·검증), `service/ScheduleBackupService`(한도·개수 확인·중복 요청·동의 확인), `service/ScheduleBackupCipher`(AES-GCM, 키 설정), `service/SchedulePayloadInspector`(JSON 형식·개수 검사), `service/ScheduleBackupPolicy`(한도 상수), `service/ScheduleBackupCreateSlots`(서버 전체·사용자별 동시 만들기 자리), `entity/ScheduleBackup`·`ScheduleBackupConsent`, `repository/…`, `dto/…`. 외부 호출이 없어 `*Client`는 없다. 탈퇴 삭제는 `auth/service/AccountDeletionService`.

테스트: 컨트롤러(401, 403 동의 없음, 400·413, 404 남의 것, 429, 동시 만들기 자리 없음 429·본문 안 읽음, 같은 사용자 동시 만들기 429·다른 사용자는 진행, 느린 본문 408·자리 반납, 길이 없는 본문 411·자리·한도 안 씀·본문 안 읽음, 성공·실패 뒤 자리 반납, `no-store`), 본문 읽기(가짜 시계로 시간 상한 408·소켓 시간 제한 408·다른 읽기 오류 400·길이 없는 본문 411·본문 1 MiB 초과 413), 동시 만들기 자리(전체·사용자별 상한·반납·두 번 닫기), 기록 이름(본문 읽기: 없음·null 통과, 코드 포인트 60자 통과·61자 400, 빈 문자열·공백만·숫자·배열 400, UTF-16 120 초과 긴 이름 400, 제어·줄 구분 문자·짝 없는 서로게이트 400, 보이는 글자 없음(NBSP·U+3164·결합 표시만·ZWJ만·ZWNJ만·태그만) 400, 공백 섞인 이름·ZWJ 이모지·피부색 악수(Java 17 Cn)·ZWJ 뒤 화살표(Sm) 이모지·잉글랜드 깃발·페르시아어 ZWNJ·아랍어·히브리어·서식 문자 섞인 이름·결합 문자 통과 / 컨트롤러: 400·201·목록 `label`·문자 검사 400·ZWJ 이모지 201 / 서비스: 암호화 저장·응답 이름, 이름 없으면 열 비움, 목록 복호화·없으면 null, 목록은 원문 없는 열 조회(`findListRowsByUserId`)만 쓰고 필드·순서 유지, 키 번호 없어 복호화 실패 시 그 항목만 null, 내려받기 이름, 중복 `requestId`는 처음 이름 / 암호화: 왕복, 원문·이름 AAD 서로 안 풀림, 다른 사용자·기록 null, 키 없음 null / 저장: DB 왕복·암호문만 저장·목록 열 조회의 순서·이름 열), 서비스(50개 409·49개 허용, 50개여도 중복 `requestId`, 동의 철회 삭제, 하나 삭제의 동의 행 잠금·조건 쿼리·0행 404, 탈퇴 삭제), 여러 개 삭제(본문 읽기: 순서 유지·50개 통과, 0개·51개·중복·대소문자 중복·UUID 아님·문자열 아님·`backupIds` 없음·배열 아님 400, 길이 없음 411, 16 KiB 초과 413 / 컨트롤러: 401, 200·`no-store`·`deletedIds`, 빈 결과 200, 400 시 서비스 안 부름, 429 `Retry-After` / 서비스: 3개 중 2개, 없는 id 섞임, 다른 사용자 id 안 지움, 50개여도 한도 1회, 한도→잠금→조회→삭제 순서·엔티티 안 읽음 / 저장: 다른 사용자 기록이 남음·삭제 쿼리에 남의 id만 넣으면 0행), payload 검사(형식·개수, 겹친 키·뒤따르는 값·중첩 키 등 트리 검사와 같은 판정), 저장(DB 왕복·사용자별 조회), 암호화(왕복, AAD 다르면 실패, 키 없음 503, 예전 키로 읽기). 동시 만들기·삭제의 실제 DB 동시 실행 테스트는 아직 없다(잠금은 호출 순서 단위 테스트와 코드로만 확인). DB가 필요한 테스트는 이 환경에서 `SPRING_DATASOURCE_PASSWORD`가 없으면 실패한다(알려진 제한).

## 8. 결정 (사용자 결정 2026-12-03)

1. 암호화: 서버 키 AES-256-GCM(4-1). 키 번호를 백업마다 저장해 키를 교체할 수 있다.
2. 보관 기한: 없음. 직접 삭제·동의 철회·탈퇴 때만 지운다(5절).
3. 동의 기록: 서버에 동의 문구 버전과 시각을 기록한다(1-1).
4. 한도: 계정당 50개(2026-12-05 변경, 예전 3개 교체 방식 대신 가득 차면 409), 형식 버전 3까지 받음, 원문 512 KiB, 일정 1000개, 만들기 1분 5회·하루 30회(3절).

## 9. 암호화 키 만들기·등록·보관 (운영자가 직접)

키 값은 채팅·이슈·커밋·로그·스크린샷에 넣지 않는다. 아래 명령의 출력은 화면에만 띄우고 바로 비밀번호 관리자로 옮긴다.

**만들기** (32바이트 난수를 base64로, 로컬 PC에서)

```powershell
$b = New-Object byte[] 32; [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [Convert]::ToBase64String($b)
```

```bash
openssl rand -base64 32
```

- 개발용과 운영용 키는 따로 만든다. 같은 키를 두 곳에 쓰지 않는다.

**등록**
- 개발 PC(Windows): 시스템 설정 > "계정의 환경 변수 편집" 창에서 사용자 변수 `SCHEDULE_BACKUP_ENCRYPTION_KEYS` = `1:<키>`, `SCHEDULE_BACKUP_ACTIVE_KEY_VERSION` = `1`을 넣는다(명령줄로 넣으면 PowerShell 기록 파일에 키가 남는다). IDE 실행 설정에 넣을 때는 저장소 밖 사용자별 실행 구성에 둔다. 넣은 뒤 터미널·IDE를 다시 열어야 읽힌다.
- 운영 서버: 배포 환경의 비밀값 기능(systemd `EnvironmentFile`을 권한 600으로, Docker/Kubernetes secret, 클라우드 Secret Manager 등)으로 두 환경 변수를 넣는다. 저장소의 `application.properties`나 배포 이미지 안에 넣지 않는다.
- 확인: 서버 시작 로그에 `Schedule backup encryption key ...` WARN·ERROR가 없으면 키를 읽은 것이다. `POST /api/v1/schedule-backups`가 503 `SCHEDULE_BACKUP_UNAVAILABLE`이면 키가 없거나 형식이 틀린 것이다.

**보관**
- 비밀번호 관리자(1Password, Bitwarden 등)에 "Tripbler 일정 백업 키 · 운영 v1"처럼 환경과 번호를 붙여 보관한다. 운영 키는 오프라인 사본(인쇄해 안전한 곳에 보관 등)도 하나 둔다.
- **키를 잃으면 그 키로 암호화한 서버 백업은 누구도 되살릴 수 없다**(운영자·개발자 포함). 서버를 옮기거나 다시 설치할 때 키도 함께 옮긴다.
- 키가 새어 나갔다고 의심되면 아래 교체를 하고, DB 덤프·백업 파일이 함께 새었는지 확인한다(키와 DB가 둘 다 새면 내용이 드러난다).

**교체**
1. 새 키를 만들어 `SCHEDULE_BACKUP_ENCRYPTION_KEYS` = `1:<예전 키>,2:<새 키>`, `SCHEDULE_BACKUP_ACTIVE_KEY_VERSION` = `2`로 바꾸고 서버를 다시 시작한다. 새 백업은 키 2로 쓰고, 예전 백업은 키 1로 읽는다.
2. 예전 키로 된 백업이 남았는지 본다: `select count(*) from schedule_backups where key_version = 1;`
3. 0이 되면(기록은 사용자가 지울 때까지 남으므로 오래 걸릴 수 있다) 키 1을 설정에서 빼고 비밀번호 관리자에 "폐기"로 표시한다. 0이 되기 전에 빼면 그 백업은 500 `SCHEDULE_BACKUP_UNREADABLE`이 된다(행은 지우지 않으므로 키를 다시 넣으면 읽힌다). 남은 백업을 새 키로 다시 암호화하는 도구는 아직 없다.
