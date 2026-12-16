# 기억하는 정보

[← 3-4. 단기 기억(대화 문맥과 실행 상태)](../02-short-term-memory.md)

## 서버와 앱의 책임
| 책임 | 서버 | 앱(Riverpod) |
|---|---|---|
| 대화 기록·실행 상태 | **원본을 가진다.** 대화 ID별로 보관하고 사용자 ID에 묶는다. | 대화 ID와 화면 표시용 상태만 가진다. |
| 지시어 해석·참조 검증 | 한다. | 하지 않는다. 화면에 보이는 목록과 선택을 그대로 보낸다. |
| 기기에만 있는 데이터(위치, 지금 탭, 지도에서 고른 장소, 여행 정보) | 요청마다 받은 값을 그 턴에만 쓴다. 대화 상태에 필요한 ID만 남긴다. | 기존 Notifier가 원본을 가진다. 보낼 때 읽어서 보낸다. |
| 화면 동작 실행 | 지시만 보낸다. | 지시를 받아 기존 Notifier를 호출한다. |
| 늦은 응답 무시 | 같은 대화의 요청을 차례로 처리하고, 새 요청이 오면 이전 턴 결과를 상태에 쓰지 않는다. | 지금 요청 ID와 다른 응답은 버린다(`AGENTS.md`의 비동기 규칙). |

앱 구성(새로 만들 것):
- `lib/providers/assistant/`에 `AssistantNotifier`(`Notifier<AssistantState>`)를 둔다. 상태는 대화 ID, 집사 단계(대기·고민·처리·답변), 말풍선 문장, 되묻기 선택지, 지금 요청 ID다. 대화 기록 전체는 들고 있지 않는다.
- 서버 호출은 `AssistantApiService`로 분리하고 provider로 주입해 테스트에서 override한다.
- 요청을 보낼 때 `ref.read`로 `tabProvider`, `mapProvider`, `dutyFreeProvider`, `exchangeProvider`(기준 통화)를 읽어 앱 상태 스냅숏을 만든다. 보낼 때만 읽으므로 `watch`하지 않는다(불필요한 재빌드 방지).
- 화면 동작 지시는 `AssistantNotifier`가 `TabNotifier`, `MapNotifier` 같은 기존 Notifier 메서드로 실행한다. 지도에 서버 결과를 그대로 표시하는 메서드처럼 필요한 것만 추가한다.
- 로그아웃·계정 변경은 `ref.listen(authProvider, …)`으로 감지한다. `MapNotifier._onAuthChanged`와 같은 방식이다.

## 대화 세션과 최근 대화 문맥
- 대화 ID는 서버가 만든다. 첫 요청에 대화 ID가 없으면 새로 만들어 응답에 담는다.
- 대화 기록은 최근 턴만 보관한다(제안: 8턴, 토큰 상한을 넘으면 오래된 턴부터 뺀다). 오래된 턴을 요약해 남기는 것은 1단계에서 하지 않는다.
- 도구 결과 원문은 대화 기록에 넣지 않는다. 답변 문장과 실행 상태의 ID만 남긴다. [3-3](../01-natural-language-understanding.md)에서 해석 단계에 도구 결과를 넣지 않는 것과 같은 이유다(외부 데이터에 섞인 지시 차단).
- 저장 위치: 1단계는 서버 메모리 TTL 저장소를 제안한다. 기존 `TimeoutFallbackCache`처럼 키 개수 상한을 둔다. 서버가 다시 시작되면 대화가 사라지며, 만료와 같게 처리한다. 확정은 [10절](../decisions.md).

## 실행 상태 구조(초안)
```json
{
  "conversationId": "c_…",
  "userId": 42,
  "turnSeq": 7,
  "lastActiveAt": "2026-12-14T10:20:00Z",
  "lastAction": {
    "turn": 6, "intent": "place.nearby", "tool": "place.nearby",
    "params": { "category": "cafe", "radiusMeters": 800 },
    "status": "success", "resultSetId": "rs_3", "executedAt": "…"
  },
  "resultSets": [
    { "id": "rs_3", "kind": "place", "turn": 6, "label": "주변 카페",
      "items": [ { "placeId": "ChIJ…", "name": "…" } ],
      "fetchedAt": "…", "superseded": false }
  ],
  "selectedPlaceId": "ChIJ…",
  "pendingAction": null
}
```
- **직전 실행(`lastAction`)**: 의도, 정규화된 매개변수, 결과 상태(성공·빈 결과·실패·취소), 결과 목록 ID, 실행 시각. "그럼 5만 엔은?"처럼 앞 요청을 바꿔 다시 하는 요청에 쓴다. 환율·시세는 결과 값 대신 기준 시각(`fetchedAt`)과 `stale` 여부만 남긴다.
- **결과 목록(`resultSets`)**: 최근 3개까지 보관한다. 장소는 ID와 이름만 남기고, 영업시간 같은 상세 정보는 저장하지 않는다(필요할 때 상세 API로 다시 조회).
- **선택한 장소(`selectedPlaceId`)**: 사용자가 지도에서 누르거나 "두 번째 거"로 고른 장소다.
- **실행 대기 작업(`pendingAction`)**: [이어지는 대화 해석](follow-up.md).

## 현재 여행과 앱 상태 활용
요청마다 앱이 보내는 스냅숏([3-3](../01-natural-language-understanding.md) 처리 흐름 1번에 추가):

| 값 | 원본 | 쓰는 곳 |
|---|---|---|
| 지금 탭 | `tabProvider` | "여기서"가 지도 화면을 뜻하는지 판단, 화면 이동 지시 여부 |
| 화면에 보이는 장소 목록(목록 ID, 표시 순서의 장소 ID들), 선택한 장소 ID | `mapProvider`(`searchResults`, `selectedPlace`) | 순번·"거기" 해석 |
| 지금 여행(여행 나라 목록, 귀국일) | `dutyFreeProvider`의 지금 여행(`DutyFreeTravel.countries`는 여러 나라일 수 있다) | 겹치는 통화(`달러`, `¥`) 해석, 환율 기본 원래 통화 후보. 나라가 여럿이고 통화가 다르면 기본값으로 쓰지 않고 되묻는다([3-3](../01-natural-language-understanding.md)). |
| 선호 통화(환율 기준 통화) | `exchangeProvider`의 기준 통화 | 바꿀 통화·표시 통화 기본값([3-3](../01-natural-language-understanding.md)) |
| 위치, 시간대, 현재 시각 | `LocationService`, 기기 | 주변 검색, 상대 날짜 |
| 직전 앱 실행 결과(`lastActionResults`: `actionId`, 상태) | `AssistantNotifier` | 결과를 바로 보고하지 않은 앱 실행(`report: "none"`)의 상태로 실행 상태를 갱신([3-5](../03-tool-execution/result-handling.md) "결과 보고와 LLM 재호출") |

- **여행 ID는 지금 앱에 없다.** 일정 여행 그룹(저장 형식 v4, 보류 중)이 생기면 `tripId`를 스냅숏에 추가한다. 그 전에는 면세의 지금 여행 정보만 쓰고 `tripId`는 비워 둔다.
- 지도 결과 순서는 **화면에 보이는 순서**를 기준으로 한다. `MapState.searchResults`는 기기 위치를 알면 거리순으로 다시 정렬되므로 서버 순서와 다를 수 있다. 그래서 앱이 보낸 표시 순서로 순번을 해석한다.
- 사용자가 AI를 거치지 않고 지도에서 직접 검색하거나 장소를 눌렀다면, 그 목록과 선택이 스냅숏에 담겨 최신 결과로 쓰인다.
- 일정·면세 구매 내용은 1단계에서 보내지 않는다(3단계에서 필요한 범위만).
