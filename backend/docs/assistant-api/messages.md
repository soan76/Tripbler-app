# 메시지 요청과 응답

[← AI 집사 API (1단계)](../assistant-api.md)

## 2. 메시지 요청

```json
{
  "requestId": "0b6f5c1e-8a53-4c0e-9d0b-6d1f1f0a7c11",
  "conversationId": "c_7f3a",
  "actionsVersion": 1,
  "input": { "type": "text", "text": "근처 카페 찾아줘" },
  "context": {
    "preferredCurrency": "KRW",
    "travelCountries": ["JP"],
    "map": {
      "resultSetId": "rs_3",
      "placeIds": ["ChIJ_a", "ChIJ_b"],
      "selectedPlaceId": null
    }
  },
  "lastActionResults": [
    { "actionId": "a_91", "status": "succeeded", "errorCode": null }
  ]
}
```

| 필드 | 필수 | 규칙 |
| --- | --- | --- |
| `requestId` | 예 | 앱이 보낼 때마다 만드는 UUID |
| `conversationId` | 아니오 | 서버가 준 값. 없거나 `null`이면 새 대화를 만든다. `choice`·`location` 입력에는 필수 |
| `actionsVersion` | 예 | 앱이 아는 실행 지시 버전. 1단계는 `1` |
| `input` | 예 | 아래 세 종류 중 하나 |
| `context` | 예 | 앱 상태. 값이 없는 필드는 생략하거나 `null` |
| `lastActionResults` | 아니오 | 지난 응답의 실행 지시 결과. 최대 5개 |

서버가 만드는 ID(`conversationId`, `pendingId`, `choiceId`, `actionId`, `resultSetId`)는 추측할 수 없는 값이며 64자 이하다. 앱은 형식을 해석하지 않는다. 예시의 짧은 값은 설명용이다.

### `input`

| `type` | 필드 | 쓰는 때 |
| --- | --- | --- |
| `text` | `text`: 앞뒤 공백을 지운 뒤 1~500자(코드 포인트) | 직접 입력한 문장. 질문에 대한 자유 답변도 포함한다 |
| `choice` | `pendingId`, `choiceId` | 선택지 버튼을 누름. LLM으로 해석하지 않는다 |
| `location` | `pendingId`, `latitude`(-90~90), `longitude`(-180~180) | 서버가 위치를 요청했을 때의 답(4절 `location`) |

### `context`

| 필드 | 규칙 | 쓰는 곳 |
| --- | --- | --- |
| `preferredCurrency` | 통화 코드 3자 | 바꿀 통화, 기준 통화 기본값 |
| `travelCountries` | 나라 코드(2자) 목록, 최대 20개 | 겹치는 통화(`달러`, `¥`) 판단 |
| `map.resultSetId` | 화면의 목록이 집사가 준 것이면 그 ID, 사용자가 직접 검색했으면 `null` | 목록 확인 |
| `map.placeIds` | **화면에 보이는 순서**의 장소 ID, 최대 20개 | "두 번째 거" |
| `map.selectedPlaceId` | 선택한 장소 ID | "거기" |

장소 ID는 `^[A-Za-z0-9_-]{1,300}$`만 받는다.

### 설계 초안에서 바꾼 점

| 설계 초안 | 계약 | 이유 |
| --- | --- | --- |
| 위치를 요청마다 스냅숏으로 보냄 | 서버가 `location`으로 요청할 때만 보냄 | 앱은 해석 전에 위치가 필요한지 알 수 없다. 주변 검색에만 보내면 위치 노출이 가장 적다. 왕복이 한 번 늘지만 LLM은 더 부르지 않는다 |
| 현재 시각, 시간대, 지금 탭, 앱 언어를 보냄 | 받지 않음 | 1단계 기능이 쓰지 않는다. 일정 기능(3단계)이나 언어를 추가할 때 선택 필드로 넣는다 |
| 문장에도 `replyTo`를 보냄 | `choice`·`location`에만 `pendingId` | 문장이 답인지 새 요청인지는 서버가 대화 상태로 판단한다 |
| `expiresAt`(시각) | `expiresInSeconds`(초) | 기기 시계가 틀려도 만료 판단이 어긋나지 않는다 |
| `report`, `requiresConfirmation` | 1단계 응답에 없음 | 조회만 하므로 쓸 일이 없다. 쓰기 작업이 생기는 3단계에서 새 지시 종류와 함께 추가한다 |

## 3. 메시지 응답

```json
{
  "requestId": "0b6f5c1e-8a53-4c0e-9d0b-6d1f1f0a7c11",
  "conversationId": "c_7f3a",
  "turnSeq": 7,
  "actionsVersion": 1,
  "status": "needs_app_action",
  "errorCode": null,
  "retryAfterSeconds": null,
  "message": null,
  "actions": [
    {
      "actionId": "a_92",
      "type": "map.showPlaces",
      "expiresInSeconds": 60,
      "data": {
        "resultSetId": "rs_4",
        "radiusMeters": null,
        "walkingMinutes": null,
        "places": [
          {
            "id": "ChIJ_a", "name": "카페 A", "latitude": 34.7025, "longitude": 135.4959,
            "address": "오사카시 기타구 ...", "rating": null, "category": "cafe", "openNow": null,
            "openingHours": null
          }
        ]
      },
      "messages": {
        "succeeded": { "templateId": "place.found", "values": { "count": 1, "label": "카페" } },
        "failed": { "templateId": "place.showFailed", "values": {} }
      }
    }
  ],
  "pending": null
}
```

모든 필드는 항상 있고, 값이 없으면 `null`(목록은 `[]`)이다.

### `status`

| 값 | 뜻 | `message` | `actions` | `pending` |
| --- | --- | --- | --- | --- |
| `completed` | 서버에서 끝났다. 빈 결과도 포함한다 | 있음 | 보조 지시가 있을 수 있음 | `continue`가 있을 수 있음 |
| `needs_app_action` | 앱이 지시를 실행해야 끝난다 | `null` | 1개 | `continue`가 있을 수 있음 |
| `needs_input` | 사용자의 답이나 위치가 필요하다 | `null` | `[]` | 있음 |
| `unsupported` | 할 수 없는 요청이다 | 있음 | `[]` | 대안 제안(`continue`)이 있을 수 있음 |
| `failed` | 해석이나 실행에 실패했다. `errorCode`가 있다 | 있음 | `[]` | `null` |
| `cancelled` | 취소됐거나 새 요청으로 대체됐다. `errorCode`가 있다 | `null` | `[]` | `null` |

- `needs_app_action`이면 앱은 지시를 실행한 **뒤에** `messages.succeeded` 또는 `messages.failed`를 보여 준다. 먼저 성공했다고 말하지 않는다.
- `completed`에 붙은 보조 지시는 `messages`가 `null`이다. 실패해도 `message`는 그대로 보여 준다.
- `pending`이 함께 있으면 결과 안내를 먼저 보여 주고 질문을 이어서 보여 준다.
- 앱은 모르는 `status`를 실패로 처리한다.

### `errorCode`

`failed`일 때:

| 값 | 상황 |
| --- | --- |
| `ASSISTANT_MODEL_UNAVAILABLE` | 집사 LLM 호출 실패(장애, 시간 초과, 제공자 한도) |
| `ASSISTANT_NOT_UNDERSTOOD` | 해석 출력이 재요청 뒤에도 형식에 맞지 않음 |
| `ASSISTANT_TIMEOUT` | 요청 하나의 상한 20초를 넘음 |
| `ASSISTANT_PENDING_ENDED` | 답한 질문이 이미 끝났거나, 만료됐거나, 다른 질문으로 바뀜 |
| `TOOL_LIMIT_REACHED` | 장소·번역 기능의 기존 호출 한도 초과. `retryAfterSeconds`가 있음 |
| `PLACE_NOT_FOUND` | 장소 상세의 대상이 제공자에 없음 |
| `PLACES_PROVIDER_UNAVAILABLE`, `EXCHANGE_PROVIDER_UNAVAILABLE`, `CRYPTO_PROVIDER_UNAVAILABLE`, `TRANSLATION_PROVIDER_UNAVAILABLE` | 외부 제공자 장애. 기존 `ErrorCode`와 같은 이름 |

`cancelled`일 때: `USER_CANCELLED`(취소 요청), `SUPERSEDED`(같은 대화에 새 요청이 들어옴). 앱은 둘 다 화면에 결과를 반영하지 않는다.

## 4. 질문과 대기 작업 (`pending`)

```json
{
  "pendingId": "p_12",
  "kind": "choice",
  "question": { "templateId": "ask.currency", "values": { "text": "달러" } },
  "choices": [
    { "choiceId": "ch_1", "label": { "templateId": "choice.currency", "values": { "currency": "USD" } } },
    { "choiceId": "ch_2", "label": { "templateId": "choice.currency", "values": { "currency": "AUD" } } }
  ],
  "expiresInSeconds": 300
}
```

| `kind` | 상황 | 앱이 보내는 답 |
| --- | --- | --- |
| `clarification` | 필수 값이 빠짐(지역, 번역할 문장 등) | `text`. `choices`는 `[]` |
| `choice` | 후보가 여럿(통화, 같은 이름의 장소) | `choice`. 문장으로 답해도 된다 |
| `continue` | 복합 요청의 남은 작업, 또는 대안 제안 | `choice`(수락·거절). "응"처럼 문장으로 답해도 된다 |
| `location` | 주변 검색에 기기 위치가 필요함 | 아래 순서 |

- 대화마다 대기 작업은 하나다. 새로 생기면 이전 것은 끝난다. `pendingId`는 한 번만 쓸 수 있다.
- 만료는 서버가 판정한다(5분). 앱의 `expiresInSeconds`는 버튼을 숨기는 데만 쓴다.
- 거절을 고르면 `completed`와 `pending.declined` 안내로 끝난다.
- 같은 항목을 두 번 물어도 채워지지 않으면 `completed`와 `ask.gaveUp`으로 끝내고, 직접 입력할 수 있는 화면을 안내한다.
- 장소 종류·지역 질문(위치 질문 포함)에 짧게(30자 이하) 답했는데 LLM이 같은 의도의 답이라고만 하고 값을 비워 오면, 서버가 사용자 문장을 그 칸에 그대로 넣는다. 의도 없이 답이라고만 하거나 다른 의도로 보면 넣지 않고 다시 묻는다. 가벼운 모델이 값을 빼서 같은 질문을 되풀이하는 것을 막는다.

`location` 처리 순서:
1. 위치 권한이 있으면 앱이 위치를 얻어 바로 `location` 입력으로 답한다. 사용자에게 질문을 보여 주지 않고 "찾고 있어요" 상태를 유지한다.
2. 권한이 없으면 질문("어느 지역에서 찾을까요?")과 **위치 권한 허용** 버튼을 함께 보여 준다. 시스템 권한 창은 버튼을 눌렀을 때만 띄운다. 허용되면 1번으로 간다.
3. 사용자가 지역을 문장으로 답하면 `text`로 보낸다. 서버는 그 지역의 장소 검색으로 바꿔 실행한다.
