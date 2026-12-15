# 3-5. 도구 실행 구조(서버 도구와 앱 실행)

[← AI 기능 개발 로드맵](../ai-assistant-roadmap.md) · 로드맵 3-5 · 적용 개발 단계: 1단계 (3단계 쓰기 도구 포함)

원칙: **실행 결과는 코드가 만든다.** LLM은 의도와 매개변수를 고를 뿐이다. 실행 지시를 만들거나, 성공 여부를 판단하거나, 숫자·장소 이름 같은 결과 값을 쓰지 않는다.

## 기능별 실행 책임
서버 도구는 HTTP로 자기 API를 다시 부르지 않고, 기존 Service 빈을 직접 호출한다. 앱 실행은 기존 Notifier 메서드를 호출한다.
- **입력 검증은 컨트롤러와 같게 한다.** 일부 검증은 Service가 아니라 컨트롤러에 있다. 예: `PlaceController`의 검색어 앞뒤 공백 제거와 1~100자 확인, 위도·경도 범위와 짝 확인(`PlaceService.searchText`는 컨트롤러가 검증했다고 가정한다). 서버 도구는 해당 컨트롤러와 **같은 검증**을 거친 뒤 Service를 부른다. 검증 규칙은 컨트롤러와 도구가 함께 쓰도록 공용 위치로 옮기고, 기존 API의 동작과 오류 응답은 바꾸지 않는다.
- **인증, 사용자별 호출 제한, 캐시는 기존 그대로다.** 사용자 ID는 인증된 토큰에서만 정한다. 호출 제한(장소 검색·상세, 번역)과 캐시(환율·시세의 `*ResponseCache`)는 Service에 있으므로 그대로 적용된다. 집사 요청이라고 한도를 따로 늘리거나 우회하지 않는다.

| 의도 | 서버가 하는 일 | 앱이 하는 일 | 완료로 보는 때 |
|---|---|---|---|
| `place.search` | `PlaceService.searchText(userId, …)` (기존 사용자별 한도 적용) | 받은 결과를 지도에 표시. `MapNotifier`에 서버 결과를 그대로 표시하는 메서드를 추가하며, 다시 검색하지 않는다. | 앱이 표시 성공을 확인한 때 |
| `place.nearby` | 스냅숏의 위치와 장소 종류로 `PlaceService.searchText(userId, query, lat, lng)`. 외부 접근이 막힌 `/nearby`와 사용자별 한도가 없는 `PlaceService.searchNearby`는 쓰지 않는다(`/nearby` 차단은 그대로 둔다). 반경을 말했으면 아래 거리 검증을 한다. | 위와 같다. 위치가 없으면 서버가 되묻기([3-3](01-natural-language-understanding.md)) | 위와 같다 |
| `place.detail` | `PlaceService.getPlaceDetails(userId, placeId)` | 받은 상세를 기존 상세 카드 상태에 반영. 기존 `PlaceDetailsCache`를 함께 쓰고 다시 조회하지 않는다. | 서버 조회 성공. 카드 표시는 지도 탭일 때만 |
| `exchange.rate` | `ExchangeService.getRates(base, targets)` (기존 `ExchangeResponseCache`) | 받은 값 표시 | 서버 조회 성공 |
| `exchange.convert` | 위와 같이 환율만 조회 | **기존 `ExchangeCalculator.convertFromBase`로 금액 계산**하고 환율 화면과 같은 형식으로 표시 | 앱 계산 성공 |
| `crypto.price` | `CryptoService.getCurrentPrice(coin, currency)` | 받은 값 표시 | 서버 조회 성공 |
| `translate.text` | `TranslationService.translate(userId, clientIp, …)` (기존 한도·모델 선택) | 번역문을 그대로 표시. 집사 LLM이 번역문을 고쳐 쓰지 않는다. | 서버 번역 성공 |
| `app.open` | 화면 이름 검증 | `TabNotifier.selectTab`, 사진 번역 화면 열기. 나침반은 따로 화면이 없어 지도 탭을 연다. | 앱이 화면 이동을 확인한 때 |
| `dutyfree.rules`(3단계) | `DutyFreeRulesService` | 받은 규칙 표시 | 서버 조회 성공 |
| `schedule.*`(3단계) | 매개변수 검증. 추가·수정은 확인 대기 작업 생성 | 조회는 `ScheduleNotifier` 상태에서 필요한 날짜만, 추가·수정은 확인 뒤 `ScheduleNotifier`로 저장 | 앱 조회·저장 성공 |
| `dutyfree.addItem`·`dutyfree.summary`(3단계) | 매개변수 정규화, 등록은 확인 대기 작업 생성 | 확인 뒤 `DutyFreeNotifier.add`, 합계는 `dutyFreeSummaryProvider` | 앱 등록·계산 성공 |
| `memory.*`(5단계) | 기억 저장·조회·삭제 Service([7-5](05-long-term-memory-rag.md#7-5-5단계-구조화된-장기-기억과-개인화)) | 없음 | 서버 저장·삭제 성공 |

- 주변 검색의 반경: 텍스트 검색은 좌표를 위치 편향(locationBias, 지금 반경 5,000m 원)으로만 넘긴다. 편향은 결과를 그 안으로 **제한하지 않는다.** 그래서 사용자가 "500m 안", "걸어서 10분"처럼 반경을 말했으면, 서버가 각 결과 좌표와 기준 위치의 실제 거리를 계산해 반경 밖 결과를 뺀다. 걸러서 0건이면 빈 결과로 안내한다. 도보 시간은 추정 환산값으로 바꾼 거리라서 안내에 추정임을 밝힌다([3-3](01-natural-language-understanding.md) 정규화). 반경을 말하지 않았으면 걸러 내지 않는다.
- 금액 계산을 앱에서 하는 이유: 환율 화면과 같은 공식, 같은 반올림, 같은 표시 형식을 쓰기 위해서다. 서버는 `base`=원래 통화, `targets`=[바꿀 통화]로 조회해 환율 하나를 넘기고, 앱은 그 환율로만 계산한다. 앱의 `ExchangeNotifier` 상태(사용자가 보던 금액, 통화 목록)는 바꾸지 않는다. 사용자가 "환율 화면에서 보여줘"라고 할 때만 기존 메서드로 바꾼다.
- 결과 데이터 상태를 그대로 넘긴다: 환율은 `ExchangeRateResponse`의 `rateDate`·`fetchedAt`·`stale`·`source`, 시세는 `CryptoPriceResponse`의 `fetchedAt`·`stale`. 앱은 환율 화면과 같은 방식으로 기준 시각, 오래된 값, 대체 출처를 표시한다. 기준 시각을 응답 받은 시각으로 바꾸지 않는다. 외부 제공자의 일시적 장애(시간 초과, 연결 실패, 429·5xx, `common/cache/ProviderFailures`)일 때만 캐시 값이 `stale: true`로 오는 서버 규칙도 그대로다.

## 실행 지시와 결과의 데이터 계약(초안)
서버 응답:
```json
{
  "requestId": "r_…", "conversationId": "c_…", "turnSeq": 7,
  "status": "completed | needs_app_action | needs_input | failed | cancelled | unsupported",
  "message": { "templateId": "place.found", "values": { "count": 3, "label": "주변 카페" } },
  "actions": [
    { "actionId": "a_…", "type": "map.showPlaces", "expiresAt": "…",
      "requiresConfirmation": false, "report": "none | result",
      "data": { "resultSetId": "rs_3", "places": [ { "placeId": "ChIJ…", "name": "…", "lat": 0, "lng": 0 } ] },
      "messages": { "succeeded": "place.found", "failed": "place.showFailed" } }
  ],
  "pending": null
}
```
앱 실행 결과(`report: "result"`일 때만 바로 보냄, 아래 "결과 보고와 LLM 재호출"):
```json
{ "requestId": "r_…", "actionId": "a_…",
  "status": "succeeded | failed | cancelled | expired | rejected",
  "errorCode": null, "result": { … }, "completedAt": "…" }
```
- `actions[].type`은 앱이 아는 값만 쓴다: `map.showPlaces`, `map.showPlaceDetail`, `exchange.calculate`, `tab.open`, `screen.open`(1단계), `schedule.query`·`schedule.save`·`dutyfree.addItem`·`dutyfree.summary`(3단계). 서버는 검증된 매개변수로만 지시를 만들고, LLM 출력을 지시에 그대로 복사하지 않는다. 4단계에 필요한 지시 종류(예: 시나리오 B에서 사진 번역 결과를 보고받는 지시, [6-6](04-ai-agent.md#6-6-복합-명령-시나리오))는 4단계 설계 때 같은 규칙으로 이 목록에 더한다. 이름과 결과 형식은 [10절](../ai-assistant-roadmap.md#10-시작-전-결정할-것)에서 정한다.
- 계약에 `actionsVersion`을 둔다. 앱이 모르는 `type`이나 버전이면 실행하지 않고 `rejected`로 처리한 뒤 "이 버전에서는 할 수 없어요" 안내를 띄운다.
- `message`는 문장이 아니라 **템플릿 ID와 값**이다. 앱이 언어별 문구에 값을 넣는다. 숫자와 장소 이름은 도구 결과에서만 채운다.

오류 응답과 정상 응답의 `failed`를 나누는 기준:

| 경우 | 응답 |
|---|---|
| 요청 자체를 받을 수 없음: 인증 실패, 요청 본문 형식·`@Valid` 검증 실패, 집사 API 자체의 요청 제한 초과, 없는 대화·다른 사용자의 대화·만료된 대화, 서버 내부 오류 | 기존 `ErrorResponse`(`BusinessException`·`ErrorCode`, HTTP 4xx·5xx). 앱은 말풍선 결과가 아니라 요청 실패로 처리한다(대화 만료는 [3-4](02-short-term-memory.md)대로 새 대화로 다시 보냄). |
| 요청을 받아 해석·실행한 결과: 도구 실패, 외부 제공자 오류, 빈 결과, 도구 Service의 사용자별 한도 초과, 검증 실패로 인한 되묻기·거절, 취소, 미지원 | HTTP 200 + 본문 `status`(`failed`, `needs_input`, `cancelled`, `unsupported` 등)와 템플릿. 실패 종류는 템플릿 ID와 `errorCode`로 나눈다. |

HTTP 상태와 오류 코드 이름, `status` 값 목록은 계약을 확정할 때 정한다([10절](../ai-assistant-roadmap.md#10-시작-전-결정할-것)).

## requestId·actionId 추적
- **`requestId`**: 사용자가 보낼 때마다 앱이 새로 만든다(UUID). 서버는 대화별로 최근 `requestId`와 그 응답을 일정 시간(제안: 10분) 보관한다. 같은 `requestId`가 다시 오면 다시 실행하지 않고 저장한 응답을 돌려준다.
- **`actionId`**: 서버가 실행 지시마다 만든다. `requestId`, 대화 ID, 사용자 ID에 묶인다. 상태는 `issued → succeeded / failed / cancelled / expired / rejected`이며, 끝난 상태는 바뀌지 않는다.
- `turnSeq`([3-4](02-short-term-memory.md))는 대화 안의 순서, `requestId`는 한 번 보낸 요청, `actionId`는 앱이 실행할 한 동작을 가리킨다.
- 로그에는 ID, 의도, 상태, 오류 코드만 남긴다. 요청 문장, 위치, 결과 내용은 남기지 않는다.

## 허용된 도구와 매개변수 검증
- **서버**: 의도 → 도구 대응표(허용 목록)에 없는 도구는 부르지 않는다. 매개변수 검증은 [3-3](01-natural-language-understanding.md)을 따른다. 결과 개수와 문자열 길이에 상한을 둔다.
- **앱도 한 번 더 확인한다**: 서버 지시라도 기존 검증 규칙을 다시 적용한다. 탭 번호는 `TabState.isValidTabIndex`, 검색어는 `SearchQueryNormalizer`, 환율은 `ExchangeCalculator.isValidRate`, 금액은 유한한 양수인지 본다. 통과하지 못하면 실행하지 않고 `rejected`로 처리한다.

## 실행 전 권한과 사용자 확인
| 확인 | 처리 |
|---|---|
| 로그인 | 엔드포인트가 인증을 요구한다([3-1](../ai-assistant-roadmap.md#3-1-구성)). 장소·번역 Service의 사용자별 한도도 그대로 적용된다. |
| 기기 권한(위치, 카메라, 마이크) | 앱이 실행 전에 확인한다. 권한이 없으면 AI 지시만으로 시스템 권한 창을 띄우지 않는다. 말풍선에 "위치 권한 허용" 버튼을 보여 주고, 사용자가 누르면 기존 권한 흐름(`permission_handler`)을 탄다. |
| 사용자 데이터를 바꾸는 실행 | 일정 저장, 면세 기록 변경, 환율 화면 통화 목록 변경은 `requiresConfirmation: true`다. [3-4](02-short-term-memory.md)의 `confirm` 대기 작업으로 확인받은 뒤에만 실행한다. |
| 작성 중인 화면을 떠나는 이동 | 일정 입력처럼 저장하지 않은 내용이 있으면(`ScheduleDraftNotifier`) 이동 전에 묻는다. |
| 조회만 하는 실행 | 바로 실행한다. |

## 완료 안내는 실제 성공을 확인한 뒤에만
- 서버 도구는 Service가 성공을 돌려준 뒤에만 `completed`가 된다. 실패는 기존 예외(`PlacesProviderException`, `ExchangeProviderException`, `TranslationProviderException`, `BusinessException`)를 실패 템플릿으로 바꾼다. 빈 결과는 성공과 다른 템플릿을 쓴다.
- 앱 실행은 앱이 실제로 실행에 성공한 뒤 `messages.succeeded` 템플릿을 보여 준다. 처리 중에는 "찾고 있어요" 같은 진행 문구만 쓰고, 결과를 미리 말하지 않는다.
- 결과를 확인하지 못하면(시간 초과, 앱 실행 상태를 모름) 성공이라고 말하지 않는다. "확인하지 못했어요"로 안내한다.

## 결과 보고와 LLM 재호출
- **단순 실행 결과는 해석 호출 외에 LLM을 더 부르지 않는다(추가 호출 0회).** 검색 N곳 표시, 환산 금액, 환율·시세, 번역문, 화면 이동은 템플릿으로 바로 안내한다. 앱 실행 결과도 서버에 바로 보내지 않는다(`report: "none"`). 그 결과 상태는 다음 요청의 스냅숏에 `lastActionResults`(actionId, status)로 실어 보내 실행 상태([3-4](02-short-term-memory.md))를 갱신한다.
- **후속 판단이 필요할 때만** `report: "result"`로 앱 결과를 바로 보낸다. 예: 복합 요청의 다음 단계가 앞 결과에 달린 경우(4단계, [6-3](04-ai-agent.md#6-3-도구-간-결과-전달tool-chaining)), 일정 저장 결과에 따라 다음 질문이 달라지는 경우. 서버는 받은 결과로 다음 단계를 정한다.
- **LLM을 다시 부르는 경우**: 일반 질문, 결과를 놓고 설명·비교·추천을 요청할 때("이 중에 조용한 데 어디야?"). 이때 LLM에는 필요한 필드만 데이터로 넘긴다. 답변 속 숫자·이름·시각은 자리표시자(`{places[1].name}`)로 쓰게 하고, 서버가 도구 결과로 채운다. 도구 결과에 없는 값을 가리키는 자리표시자가 있으면 그 답변을 버리고 템플릿 안내로 대신한다.
- 자리표시자 규칙은 **도구 결과에서 온 값**에만 적용한다. 도구를 쓰지 않는 일반 질문의 답변(예: "오사카는 3~4박이 많아요")은 자리표시자 없이 쓴다. 다만 환율, 영업시간, 시세처럼 도구로 확인해야 하는 값을 도구 없이 단정하지 않는다([3-3](01-natural-language-understanding.md) "지원하지 않는 요청 감지").
- **요청당 LLM 호출 상한**: 1단계는 해석, 출력 오류 재요청, 답변을 합쳐 3회(제안)다. 출력 오류 재요청도 센다. 4단계 상한은 [6-5](04-ai-agent.md#6-5-실행-관리), 확정은 [10절](../ai-assistant-roadmap.md#10-시작-전-결정할-것).

## 멱등성(중복 실행 방지)
- 서버: 같은 `requestId`는 한 번만 실행한다(위 "requestId·actionId 추적"). 같은 `actionId` 결과 보고가 다시 오면 처음 기록한 결과를 돌려준다. 같은 `pendingId` 확인도 한 번만 실행한다([3-4](02-short-term-memory.md)).
- 앱: `AssistantNotifier`가 이번 대화에서 실행한 `actionId`를 기억한다. 같은 지시가 다시 와도(재전송, 응답 중복) 두 번 실행하지 않는다.
- 쓰기 작업(3단계)은 같은 `actionId`로 두 번 저장되지 않아야 한다. 앱이 강제 종료된 뒤 같은 지시를 다시 받은 경우도 포함한다.
- `actionId` 기록 위치는 **3단계 구현 전에 정한다**([10절](../ai-assistant-roadmap.md#10-시작-전-결정할-것)). 지금 `ScheduleItem`·`DutyFreeItem`에는 `actionId` 필드가 없다. 비교할 점:
  - 모델에 필드를 넣으면 저장과 기록이 한 번에 쓰여 강제 종료에도 어긋나지 않는다. 대신 저장 형식(`schedule.items.v1`, `dutyFree.trip.v1`)과 일정 암호화 백업의 내용이 바뀌므로 이전 형식 읽기와 백업 복원 호환을 확인해야 한다.
  - 처리한 `actionId`를 따로 저장하면 기존 형식은 그대로다. 대신 저장과 기록이 따로 쓰이므로, 그 사이에 앱이 강제 종료되면 중복이나 누락이 생길 수 있다.

## 시간 초과, 취소, 재시도, 만료
| 경우 | 처리 |
|---|---|
| 서버 도구 시간 초과 | 각 `*Client`에 있는 기존 시간 제한을 그대로 쓴다. 집사 **HTTP 요청 하나**에도 상한을 둔다(제안: 20초). 넘으면 끝나지 않은 단계를 `failed`(시간 초과 템플릿)로 처리한다. 캐시 대체값이 오면 성공 + `stale`로 안내한다. 여러 요청에 걸친 4단계 계획 전체의 상한은 따로 둔다([6-5](04-ai-agent.md#6-5-실행-관리)). |
| 앱의 응답 대기 시간 초과 | 진행 표시를 끝내고 "응답이 늦어요, 다시 시도할까요?"를 보여 준다. 늦게 온 응답은 버린다. |
| 네트워크 오류로 응답을 못 받음 | 같은 `requestId`로 한 번만 자동 재전송한다(서버가 중복 실행하지 않으므로 안전). 사용자가 "다시 시도"를 누르면 새 `requestId`로 보낸다. |
| 사용자 취소 | 앱이 취소 요청(`requestId`)을 보내고 바로 화면을 대기 상태로 돌린다. 서버는 취소 요청을 일반 요청 대기열과 따로 받아 바로 처리한다([3-4](02-short-term-memory.md) 턴 순서). 남은 단계를 실행하지 않고, 이미 나간 외부 호출 결과는 상태에 쓰지 않는다([3-4](02-short-term-memory.md) 턴 순서). 이미 실행된 조회는 되돌리지 않는다. |
| 만료된 실행 지시 | `expiresAt`(제안: 발급 후 60초)이 지난 지시는 앱이 실행하지 않는다. 앱이 백그라운드에 있다가 늦게 받은 지시가 그 예다. 결과는 `expired`로 처리하고 "요청이 오래되어 실행하지 않았어요"로 안내한다. |
| 앱 실행 실패 | `failed` + 오류 코드. 자동 재시도하지 않고 실패 템플릿과 다시 시도 버튼을 보여 준다. |

## 화면 이동과 새 요청 뒤 이전 응답 무효화
- **새 요청**: 앱은 지금 `requestId`와 다른 응답과 지시를 버린다. 서버는 이전 턴을 대체됨으로 표시한다([3-4](02-short-term-memory.md) 턴 순서).
- **사용자가 직접 탭을 옮긴 경우**: 처리 중이던 요청의 화면 이동 지시(`tab.open`, 지도 탭으로 데려가는 `map.showPlaces`)는 실행하지 않는다. 사용자를 원래 화면으로 끌고 가지 않는다. 결과는 대화 상태에 남겨 두고 말풍선에 "결과 보기" 버튼만 띄운다. 되묻기 상태는 [3-3](01-natural-language-understanding.md)대로 끝낸다.
- **로그아웃·계정 변경**: 진행 중인 요청과 남은 지시를 모두 버린다([3-4](02-short-term-memory.md)).
- 지시는 위젯이 아니라 Notifier가 실행한다. 그래서 화면이 사라진 뒤에 위젯 상태를 건드리는 일이 없다.

## 실행 구조 완료 조건
- **성공**: 각 1단계 의도에서 Service 또는 앱 Notifier가 성공한 뒤에만 완료 문구가 나온다. 문구 속 숫자·이름·시각이 도구 결과와 일치한다. 환산 금액은 같은 환율로 환율 화면에서 계산한 값과 같다.
- **데이터 상태**: `stale: true`나 대체 출처로 온 환율·시세가 기준 시각과 함께 "오래된 값"으로 표시되고, 기준 시각이 응답 받은 시각으로 바뀌지 않는다.
- **실패**: 외부 오류, 빈 결과, 권한 없음, 앱 실행 실패, 검증 실패(`rejected`), 모르는 지시 형식이 각각 다른 문구로 나오고, 성공 문구가 나오지 않는다.
- **취소**: 진행 중인 요청이 끝나기를 기다리지 않고 취소가 처리된다. 취소 뒤 늦게 온 서버 결과와 지시가 화면, 지도, 실행 상태 어디에도 반영되지 않는다.
- **중복 요청**: 같은 `requestId` 재전송, 같은 `actionId` 재수신, 같은 `pendingId` 확인 두 번에도 장소 API 호출, 화면 이동, 저장이 한 번만 일어난다. 서버 테스트에서 Service 호출 횟수로 확인한다.
- **만료·이동**: 만료된 지시와 사용자가 탭을 옮긴 뒤 도착한 이동 지시는 실행되지 않는다.
- **LLM 재호출**: 단순 결과에서는 해석 호출(출력 오류 재요청 포함) 외 추가 LLM 호출이 0번이다(가짜 LLM 호출 횟수로 확인). 요청당 LLM 호출이 상한을 넘지 않는다. 자리표시자가 도구 결과에 없는 값을 가리키는 답변은 버려진다.
- **주변 검색**: `/nearby`와 `PlaceService.searchNearby`가 호출되지 않는다. 반경을 말한 요청에서 반경 밖 결과가 표시되지 않는다. 컨트롤러 검증에 걸리는 값(빈 검색어, 100자 초과, 범위 밖 좌표)으로 Service가 호출되지 않는다.
- **오류 응답 구분**: 요청을 받을 수 없는 경우는 `ErrorResponse`, 실행 결과의 실패는 HTTP 200 + `status`로 온다(위 표).
- 서버 Service와 앱 Notifier는 기존 테스트 방식대로 대역(provider override, 가짜 Client)으로 확인하며, 실제 외부 API를 호출하지 않는다.
