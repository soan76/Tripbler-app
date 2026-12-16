# 실행 지시와 결과 계약

[← 3-5. 도구 실행 구조(서버 도구와 앱 실행)](../03-tool-execution.md)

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
앱 실행 결과(`report: "result"`일 때만 바로 보냄, [결과 보고와 LLM 재호출](result-handling.md)):
```json
{ "requestId": "r_…", "actionId": "a_…",
  "status": "succeeded | failed | cancelled | expired | rejected",
  "errorCode": null, "result": { … }, "completedAt": "…" }
```
- `actions[].type`은 앱이 아는 값만 쓴다: `map.showPlaces`, `map.showPlaceDetail`, `exchange.calculate`, `tab.open`, `screen.open`(1단계), `schedule.query`·`schedule.save`·`dutyfree.addItem`·`dutyfree.summary`(3단계). 서버는 검증된 매개변수로만 지시를 만들고, LLM 출력을 지시에 그대로 복사하지 않는다. 4단계에 필요한 지시 종류(예: 시나리오 B에서 사진 번역 결과를 보고받는 지시, [6-6](../04-ai-agent.md#6-6-복합-명령-시나리오))는 4단계 설계 때 같은 규칙으로 이 목록에 더한다. 이름과 결과 형식은 [10절](../decisions.md)에서 정한다.
- 계약에 `actionsVersion`을 둔다. 앱이 모르는 `type`이나 버전이면 실행하지 않고 `rejected`로 처리한 뒤 "이 버전에서는 할 수 없어요" 안내를 띄운다.
- `message`는 문장이 아니라 **템플릿 ID와 값**이다. 앱이 언어별 문구에 값을 넣는다. 숫자와 장소 이름은 도구 결과에서만 채운다.

오류 응답과 정상 응답의 `failed`를 나누는 기준:

| 경우 | 응답 |
|---|---|
| 요청 자체를 받을 수 없음: 인증 실패, 요청 본문 형식·`@Valid` 검증 실패, 집사 API 자체의 요청 제한 초과, 없는 대화·다른 사용자의 대화·만료된 대화, 서버 내부 오류 | 기존 `ErrorResponse`(`BusinessException`·`ErrorCode`, HTTP 4xx·5xx). 앱은 말풍선 결과가 아니라 요청 실패로 처리한다(대화 만료는 [3-4](../02-short-term-memory.md)대로 새 대화로 다시 보냄). |
| 요청을 받아 해석·실행한 결과: 도구 실패, 외부 제공자 오류, 빈 결과, 도구 Service의 사용자별 한도 초과, 검증 실패로 인한 되묻기·거절, 취소, 미지원 | HTTP 200 + 본문 `status`(`failed`, `needs_input`, `cancelled`, `unsupported` 등)와 템플릿. 실패 종류는 템플릿 ID와 `errorCode`로 나눈다. |

HTTP 상태와 오류 코드 이름, `status` 값 목록은 계약을 확정할 때 정한다([10절](../decisions.md)).

## requestId·actionId 추적
- **`requestId`**: 사용자가 보낼 때마다 앱이 새로 만든다(UUID). 서버는 대화별로 최근 `requestId`와 그 응답을 일정 시간(제안: 10분) 보관한다. 같은 `requestId`가 다시 오면 다시 실행하지 않고 저장한 응답을 돌려준다.
- **`actionId`**: 서버가 실행 지시마다 만든다. `requestId`, 대화 ID, 사용자 ID에 묶인다. 상태는 `issued → succeeded / failed / cancelled / expired / rejected`이며, 끝난 상태는 바뀌지 않는다.
- `turnSeq`([3-4](../02-short-term-memory.md))는 대화 안의 순서, `requestId`는 한 번 보낸 요청, `actionId`는 앱이 실행할 한 동작을 가리킨다.
- 로그에는 ID, 의도, 상태, 오류 코드만 남긴다. 요청 문장, 위치, 결과 내용은 남기지 않는다.
