# 호출 제한과 HTTP 오류

[← AI 집사 API (1단계)](../assistant-api.md)

## 9. 호출 제한과 크기

| 대상 | 값 | 세는 것 |
| --- | --- | --- |
| 사용자 1분 | 10번 | `messages` 요청 전부 |
| 사용자 하루 | 50번 | `text` 입력만 |
| 서버 전체 하루 | 1,000번 | `text` 입력만 |
| 동시 처리 | 사용자 2개, 전체 8개 | `messages` 요청 |
| 요청 본문 | 16KB | 넘으면 `413 PAYLOAD_TOO_LARGE` |
| 집사 LLM 호출 | 요청당 3번 | 출력 오류 재요청 포함 |
| LLM 답변 | 800자 | `answer.text` |

- 선택지와 위치 답은 사용자가 새로 요청한 것이 아니므로 하루 한도에 세지 않는다. 한 번만 쓸 수 있는 `pendingId`가 필요해 이것만으로 계속 호출할 수는 없다.
- 하루는 기존 제한기(`AuthRateLimiter`, `RateLimitBucket`)와 같은 **최근 24시간**이다. 자정에 초기화되지 않는다.
- 저장한 응답을 돌려준 재전송, 입력 검증에 실패한 요청, 취소와 삭제는 세지 않는다.
- 장소 검색은 기존 한도(사용자 하루 50번, 서버 전체 1시간 125번 등)도 함께 적용된다. 넘으면 `failed`·`TOOL_LIMIT_REACHED`다.
- 전체 한도는 여러 계정으로 채울 수 있다(사용자 하루 한도 기준 계정 20개). 장소 API와 같은 한계이며, 공개 전에 IP별 한도나 가입 인증과 함께 다시 정한다.
- 기록은 서버 메모리에 있어 서버 한 대 기준이고, 재시작하면 초기화된다.

## 10. HTTP 오류

요청 자체를 받을 수 없을 때만 `ErrorResponse`(`timestamp`, `status`, `code`, `message`, `path`)로 응답한다. 해석이나 실행의 실패는 HTTP 200과 본문 `status`로 알린다.

| 상황 | 상태 | `code` | 앱 처리 |
| --- | --- | --- | --- |
| 본문 형식·검증 오류, 같은 `requestId`에 다른 본문 | 400 | `INVALID_REQUEST` | 다시 보내지 않음 |
| 토큰 없음·만료 | 401 | `UNAUTHORIZED` | 기존 토큰 재발급 뒤 같은 `requestId`로 재시도. 실패하면 로그인 안내 |
| 없는·만료된·다른 사용자의 대화(구분하지 않음) | 404 | `ASSISTANT_CONVERSATION_NOT_FOUND` (신규) | [8절](lifecycle.md) |
| 본문이 너무 큼 | 413 | `PAYLOAD_TOO_LARGE` | 다시 보내지 않음 |
| 집사 호출 한도, 동시 처리 초과 | 429 | `TOO_MANY_REQUESTS` | `Retry-After`(초)로 안내. 자동 재시도하지 않음 |
| 서버 내부 오류 | 500 | `INTERNAL_SERVER_ERROR` | 다시 시도 안내 |
| 집사 기능이 꺼졌거나 LLM 키가 없음 | 503 | `ASSISTANT_UNAVAILABLE` (신규) | 지금 사용할 수 없음 안내 |

비로그인 사용자는 앱이 AI 버튼에서 바로 로그인 화면을 열어 이 API를 부르지 않는다.
