# AI 집사 API (1단계)

2026-12-16 · 계약 확정 · 상태: **서버 구현(2026-12-17, 미커밋)**. 코드는 `assistant/` 패키지. 실제 Gemini 호출과 평가는 사용자 승인 뒤에 한다(가짜 LLM 테스트만 실행).

여행 집사 AI의 앱·서버 계약이다. 배경과 내부 규칙은 설계 문서를 따르고, 요청·응답 형식은 이 문서와 `assistant-api/`의 세부 문서를 기준으로 한다.
설계: [로드맵](../../docs/ai-assistant-roadmap.md), [자연어 이해](../../docs/ai-assistant/01-natural-language-understanding.md), [단기 기억](../../docs/ai-assistant/02-short-term-memory.md), [도구 실행](../../docs/ai-assistant/03-tool-execution.md), [평가](../../docs/ai-assistant/06-evaluation.md)

사용자가 확정한 값은 11절에 모았다.

## 1. 엔드포인트

| 엔드포인트 | 용도 | 성공 |
| --- | --- | --- |
| `POST /api/v1/assistant/messages` | 문장, 선택지 답, 위치를 보내고 결과를 받는다 | 200 |
| `POST /api/v1/assistant/requests/{requestId}/cancel` | 처리 중인 요청 취소 | 204 |
| `DELETE /api/v1/assistant/conversations/{conversationId}` | 대화 삭제(새 대화 시작, 로그아웃) | 204 |

- 모두 **로그인 필요**. 사용자는 JWT `sub`로만 정하고, 본문으로 사용자 ID를 받지 않는다.
- `SecurityConfig`의 마지막 규칙이 `anyRequest().permitAll()`이므로 `/api/v1/assistant/**`에 `authenticated()` 규칙을 **반드시 추가한다**. 빠뜨리면 로그인 없이 열린다.
- 요청과 응답은 JSON(UTF-8)이다. 응답은 한 번에 보낸다. 스트리밍은 쓰지 않는다.
- 1단계에는 앱 실행 결과를 따로 보고하는 엔드포인트가 없다. 결과는 다음 요청의 `lastActionResults`에 싣는다.

## 11. 확정한 값 (2026-12-16, 사용자 결정)

1. LLM 제공사에 보내는 범위는 [privacy.md](assistant-api/privacy.md)의 표대로 한다.
2. 스트리밍을 쓰지 않는다.
3. 장소 상세 조회에 영업시간을 추가해 종료·재개 시각까지 답한다. 요일별 전체 영업시간표 화면은 추후 구현한다.
4. 문장 500자, 답변 800자, 본문 16KB, 금액 상한 1조
5. 사용자 1분 10번, 동시 처리 사용자 2개·전체 8개, 앱 대기 25초

## 변경할 내용으로 찾기

| 문서 | 담당 범위 |
| --- | --- |
| [메시지 요청과 응답](assistant-api/messages.md) | 요청 필드, 응답 모양, `status`·`errorCode`, 질문과 대기 작업 |
| [실행 지시](assistant-api/actions.md) | 앱 실행 지시 종류와 데이터, 앱의 실행 규칙, `lastActionResults` |
| [의도별 결과와 문구](assistant-api/results.md) | 문구 템플릿, 의도별로 부를 서비스와 결과, 영업시간 답 예시 |
| [중복, 순서, 취소, 대화 수명](assistant-api/lifecycle.md) | 재전송, 새 요청, 취소, 대화 만료와 삭제 |
| [호출 제한과 HTTP 오류](assistant-api/limits-and-errors.md) | 횟수·크기 제한, HTTP 상태와 앱 처리 |
| [LLM 제공사에 보내는 범위](assistant-api/privacy.md) | 보내는 정보와 보내지 않는 정보, 보관과 로그 |

규칙을 바꿀 때는 담당 문서만 고치고, 다른 문서에서는 링크로 참조한다.

## 12. 구현할 때 확인할 것
- 컨트롤러 테스트: 401(세 엔드포인트 모두), 400, 404(만료와 다른 사용자가 같은 응답), 413, 429와 `Retry-After`, 503.
- 서비스 테스트(가짜 LLM): [3절의 상태별 응답 모양, 4절의 대기 작업](assistant-api/messages.md), [8절의 재전송·취소·대체](assistant-api/lifecycle.md). 같은 `requestId` 두 번에도 도구 호출은 한 번이다.
- 대화·응답 보관소에 개수 상한을 두고, 가득 찼을 때의 동작을 테스트한다.
- 영업시간: 장소 상세 API의 `openingHours`는 구현돼 있다([영업시간](places-api/opening-hours.md)). 집사 쪽은 `place.hours`의 상태별 문구, 정보 부족 안내, 상세 조회 1회를 테스트한다.
- 앱: `ApiConfig`에 경로를 추가하고, 모르는 `status`·`type`·`templateId` 처리와 만료·탭 이동을 테스트한다.
- `SecurityConfig`를 바꾸므로 `code-inspector`와 함께 `security-reviewer`로 점검한다.
