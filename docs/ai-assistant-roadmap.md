# Tripbler AI 기능 개발 로드맵

2026-12-14 · 계획 문서 · 관련: [여행 집사 AI 설계](mockups/ai-butler.md), [체험용 HTML](mockups/ai-butler.html)

상태: 계획만 있다. 앱과 서버 모두 구현하지 않았다. 개발은 사용자가 명시적으로 구현을 요청할 때 시작한다. 이는 `AGENTS.md`의 기존 규칙과 같으며, 개발을 시작하려고 `AGENTS.md`를 바꾸지 않는다.

## 문서 구성

이 문서는 단계, 의존 관계, 1단계의 구성과 도구 구분, 공통 원칙, 결정 항목을 다룬다. 책임별 세부 설계는 아래 문서에 있다. **파일 앞 번호(01~06)는 읽는 순서일 뿐, 개발 단계 번호가 아니다.** 개발 단계는 2절의 1~7단계를 따른다.

| 문서 | 역할 | 로드맵 절 | 적용 개발 단계 |
|---|---|---|---|
| [01 자연어 이해](ai-assistant/01-natural-language-understanding.md) | 의도·개체·매개변수 해석, 정규화·검증, 되묻기, 미지원·복합 의도 감지 | 3-3 | 1단계(3·5단계 의도 포함) |
| [02 단기 기억](ai-assistant/02-short-term-memory.md) | 대화 기록과 실행 상태, 대기 작업, 지시어 해석, 만료·무효화 | 3-4 | 1단계 |
| [03 도구 실행](ai-assistant/03-tool-execution.md) | 서버 도구·앱 실행 책임, 실행 지시·결과 계약, 멱등성, 취소·만료 | 3-5 | 1단계(3단계 쓰기 도구 포함) |
| [04 AI Agent](ai-assistant/04-ai-agent.md) | 작업 분해, 실행 계획, 결과 전달, 부분 성공, 복합 시나리오 | 6절 | 4단계 |
| [05 장기 기억·RAG](ai-assistant/05-long-term-memory-rag.md) | 기억 유형과 우선순위, 동의·삭제, 구조화 기억, Embedding·RAG, 추천 | 7절 | 5~7단계 |
| [06 평가](ai-assistant/06-evaluation.md) | 가짜 LLM 자동화 테스트, 실제 모델 평가, 안전성·운영 검증 | 9절 | 모든 단계 |

실행형 AI(01~04)가 중심이고, 기억형 AI(02의 단기 기억, 05의 장기 기억·RAG)는 실행에 필요한 정보를 보완한다.

## 1. 지금 있는 것

| 항목 | 상태 |
|---|---|
| LLM 호출 | 백엔드 번역 기능에 있다(`translation/client`의 `HttpAiTextTranslationClient`, Gemini·GPT 클라이언트). 키는 서버 환경 변수 `GEMINI_API_KEY`, `OPENAI_API_KEY`로만 넣는다. 함수 호출과 대화 문맥은 없다. |
| 여행 집사 화면 | 설계와 브라우저 목업만 있다. 목업은 정규식으로 요청을 나누고 미리 적은 답변을 보여 준다. |
| 위치 | 앱 `geolocator`, `LocationService` |
| 음성 인식 | 없다. |
| 기기 ML | ML Kit 문자 인식·번역·언어 감지. 대화나 의도 파악에는 쓰지 않는다. |

## 2. 단계

| 단계 | 내용 | 선행 단계 | 우선순위 | 절 |
|---|---|---|---|---|
| 1 | 대화 에이전트 MVP: 자연어 이해(구조화된 출력) + 함수 호출 + 대화 문맥 + 화면 동작 지시 | — | 최우선 | 3 |
| 2 | 음성 입력(STT) | 1(입력만 붙이므로 함께 진행 가능) | 높음 | 4 |
| 3 | 도구 확장: 일정·면세, 쓰기 작업 | 1 | 높음 | 5 |
| 4 | 복합 명령과 AI Agent: 작업 분해, 실행 계획, 도구 간 결과 전달 | 3 | 높음 | 6 |
| 5 | 구조화된 장기 기억과 개인화: 숙소·선호를 저장하고 Function Calling으로 조회 | 3(기억 저장·삭제가 3단계의 확인 흐름과 쓰기 규칙을 쓴다. 일정 조회도 3) | 중간 | 7 |
| 6 | 의미 기반 장기 기억과 외부 지식 RAG(Embedding + pgvector 검토) | 5, [7-6](ai-assistant/05-long-term-memory-rag.md#7-6-6단계-의미-기반-장기-기억과-외부-지식-rag) 도입 조건 충족 | 필요할 때 | 7 |
| 7 | 추천: 추론한 선호로 도구 결과 정렬 | 5(추론 동의), 6은 선택 | 장기 | 7 |

평가와 검증은 모든 단계에 [9절](ai-assistant/06-evaluation.md)을 적용한다.

Tripbler AI는 **실행형 AI가 중심이고 기억형 AI가 보조**한다. 1~4단계는 기능을 실행하는 능력을, 5~7단계는 실행에 필요한 정보를 기억에서 찾아 보완하는 능력을 더한다. 기억은 현재 요청을 덮어쓰지 않으며, 기억이 필요 없는 요청은 기억을 조회하지 않는다([7절](ai-assistant/05-long-term-memory-rag.md)).

처음 검토한 8단계안에서 바꾼 점:
- **LLM 자연어 처리·Function Calling·대화 문맥 관리를 1단계 하나로 묶었다.** LLM 호출은 이미 있고, 설계의 기본 흐름("카페를 찾아줘" → "어느 지역요?" → "오사카역" → 지도 검색)은 셋이 모두 있어야 동작한다.
- **Embedding·Vector DB·RAG를 6단계 하나로 묶고 뒤로 보냈다.** Embedding과 Vector DB는 RAG를 위한 수단이라 RAG 대상을 정한 뒤 고른다. 일정·면세 규칙·환율처럼 형식이 정해진 데이터는 RAG가 아니라 함수 호출로 조회한다.
- **Vector DB는 pgvector를 먼저 검토한다.** 백엔드가 이미 PostgreSQL을 쓴다. 운영 DB에서 쓸 수 있는지는 [7-6](ai-assistant/05-long-term-memory-rag.md#7-6-6단계-의미-기반-장기-기억과-외부-지식-rag)에서 확인한다.
- **복합 명령과 AI Agent를 4단계로 따로 뒀다.** 여러 도구를 잇는 일은 3단계의 쓰기 도구와 확인 흐름이 있어야 의미가 있고, 계획·의존 관계·부분 실패 처리가 따로 필요하다.
- **개인화는 구조화된 기억부터 한다.** 숙소·선호 통화처럼 형식이 정해진 기억은 Function Calling으로 조회한다. Embedding은 자유 문장 메모나 외부 문서가 실제로 필요해질 때 도입한다. 추천은 사용 기록이 쌓인 뒤 의미가 있다.

## 3. 1단계: 대화 에이전트 MVP

### 3-1. 구성
- 백엔드에 `/api/v1/assistant` 엔드포인트를 둔다. 로그인을 요구한다(`SecurityConfig`에 반영).
- 기존 LLM 클라이언트 구조를 재사용한다. LLM은 요청을 구조화된 출력(의도와 매개변수)으로 바꾸고, 서버가 그 값을 정규화·검증한 뒤 도구를 실행한다. 단순 결과는 템플릿으로 안내하고, 판단이 필요할 때만 도구 결과를 LLM에 넘긴다. 자세한 흐름은 [3-3](ai-assistant/01-natural-language-understanding.md), 실행 구조는 [3-5](ai-assistant/03-tool-execution.md).
- 대화 문맥(단기 기억)은 대화 기록과 구조화된 실행 상태로 나눠 관리한다. 자세한 내용은 [3-4](ai-assistant/02-short-term-memory.md).
- 응답에는 답변 문장과 함께 **화면 동작 지시**를 담을 수 있게 한다.

### 3-2. 도구는 두 종류로 나눈다

**서버 도구**: 백엔드가 기존 서비스를 직접 호출한다.

| 도구 | 기존 기능 | 단계 |
|---|---|---|
| 장소 검색·주변 장소·상세 | `place` (`/api/v1/places/search`, `/{placeId}`). 주변 장소도 좌표를 넣은 텍스트 검색(`PlaceService.searchText`)으로 처리한다. `/nearby`는 외부 접근이 막혀 있고 사용자별 호출 제한이 없어 막힌 채로 두고 쓰지 않는다([3-5](ai-assistant/03-tool-execution.md)). | 1 |
| 환율 조회(금액 계산은 앱, [3-5](ai-assistant/03-tool-execution.md)) | `exchange` (`/api/v1/exchange/rates`), 필요하면 `crypto` | 1 |
| 텍스트 번역 | `translation` | 1 |
| 면세 규칙 조회 | `dutyfree` (`/api/v1/duty-free/rules`) | 3 |

**앱 동작**: 데이터나 기능이 기기에만 있어 앱이 처리한다.

| 동작 | 이유 | 단계 |
|---|---|---|
| 화면 이동과 결과 표시(예: 지도 탭으로 가서 장소 표시) | 화면 상태는 앱에 있다(`TabNotifier`, 지도 상태). | 1 |
| 현재 위치 전달 | 위치는 기기에서 얻는다. 요청 스냅숏에 담아 보낸다([3-4](ai-assistant/02-short-term-memory.md)). | 1 |
| 일정 조회·추가·수정 | 일정은 기기에 저장된다(`schedule.items.v1`). 서버에는 암호화된 백업만 있다. | 3 |
| 면세 구매 기록 조회, 상품 등록(확인 후) | 기기에 저장된다(`dutyFree.trip.v1`). | 3 |
| 카메라·사진 번역 화면 열기 | 기기 기능이다. 해당 화면을 여는 지시로 처리한다(`app.open`). 나침반은 따로 화면이 없고 지도 탭 안에 있어 지도 탭 열기로 처리한다. | 1 |

기능별 실행 주체, 실행 지시와 결과의 데이터 계약, 중복·취소·만료 처리는 [3-5](ai-assistant/03-tool-execution.md)에 정한다. 구현할 때 이를 `backend/docs/assistant-api.md`로 옮긴다.

### 3-3. 자연어 이해(NLU)

[ai-assistant/01-natural-language-understanding.md](ai-assistant/01-natural-language-understanding.md): 요청을 구조화된 출력으로 해석하고, 서버 코드가 정규화·검증한다. 의도·개체·매개변수 표, 되묻기, 미지원·복합 의도 감지, 기능별 요청 예시와 NLU 완료 조건.

### 3-4. 단기 기억(대화 문맥과 실행 상태)

[ai-assistant/02-short-term-memory.md](ai-assistant/02-short-term-memory.md): 대화 기록과 구조화된 실행 상태를 나눈다. 서버·앱 책임, 실행 대기 작업, 지시어 해석, 수정·취소, 만료, 연속 대화 시나리오와 완료 조건.

### 3-5. 도구 실행 구조(서버 도구와 앱 실행)

[ai-assistant/03-tool-execution.md](ai-assistant/03-tool-execution.md): 기능별 실행 주체, 실행 지시·결과 데이터 계약, `requestId`·`actionId` 추적, 권한·확인, 멱등성, 시간 초과·취소·만료, 실행 구조 완료 조건.

### 3-6. 완료 조건
- 설계 문서의 세 흐름이 실제로 동작한다: 기능 요청("근처 카페를 찾아줘" → 지도 표시), 일반 질문("오사카 여행은 몇 박이 좋아?" → 답변), 정보 부족("카페를 찾아줘" → 지역 질문 → 검색).
- [3-3](ai-assistant/01-natural-language-understanding.md)의 NLU, [3-4](ai-assistant/02-short-term-memory.md)의 단기 기억, [3-5](ai-assistant/03-tool-execution.md)의 실행 구조 완료 조건을 만족한다.
- 빈 결과·실패·취소가 서로 다른 문구로 나오고, 새 요청·취소·탭 이동 뒤에 이전 결과가 끼어들지 않는다.
- **자동화 테스트**: 일반 테스트(`./gradlew test`, `flutter test --no-pub`)는 가짜 LLM과 대역 Service·Client만 쓰고 실제 외부 API를 호출하지 않는다. 1단계에 해당하는 [9-5](ai-assistant/06-evaluation.md#9-5-단계별-적용)의 자동화 테스트([9-2](ai-assistant/06-evaluation.md#9-2-가짜-llm-기반-자동화-테스트))가 모두 통과한다.
- **실제 AI 모델 평가**: 일반 테스트와 분리한 전용 작업으로, 사람이 명시적으로 실행할 때만 실제 Gemini·GPT API를 호출한다. 그 결과가 [9-3](ai-assistant/06-evaluation.md#9-3-실제-ai-모델-평가) 목표를 넘는다.

## 4. 2단계: 음성 입력
- 기기 음성 인식(Android SpeechRecognizer, iOS Speech)을 쓰고 인식된 문장만 에이전트로 보낸다. 패키지 후보는 `speech_to_text`.
- 설계대로 마이크를 누를 때만 듣고, 인식 중인 문장을 보여 주며, 화면을 떠나면 입력을 끝낸다.
- 권한 거부·인식 실패·언어 미지원을 구분해 안내한다.
- **완료 조건**: 인식한 문장이 텍스트 입력과 같은 경로([3-3](ai-assistant/01-natural-language-understanding.md))로 처리된다. 권한 거부, 인식 실패, 화면 이탈 때 듣기가 멈추고 각각 다른 안내가 나온다. 실기기 확인과 평가는 [9-5](ai-assistant/06-evaluation.md#9-5-단계별-적용)를 따른다.

## 5. 3단계: 도구 확장
- [3-2](#3-2-도구는-두-종류로-나눈다)의 3단계 도구를 연결한다.
- 조회는 바로 실행하고, 일정 추가·수정, 면세 상품 등록 같은 쓰기 작업은 사용자 확인 뒤 실행한다.
- 여러 도구를 이어 실행하는 복합 명령은 4단계([6절](ai-assistant/04-ai-agent.md))에서 한다.
- **완료 조건**: 3단계 의도가 [3-5](ai-assistant/03-tool-execution.md) 실행 구조 완료 조건을 만족한다. 쓰기 작업은 확인 없이 실행되지 않고, 같은 `actionId`로 두 번 저장되지 않는다. 1단계에서 "아직 지원하지 않는 기능"으로 안내하던 일정·면세 요청이 실제로 실행된다.

## 6. 4단계: 복합 명령과 AI Agent

[ai-assistant/04-ai-agent.md](ai-assistant/04-ai-agent.md): 1~3단계 도구를 이어 한 요청을 끝까지 처리한다. 작업 분해, 실행 계획, 의존 관계, 결과 전달, 사용자 확인 대기와 재개, 부분 성공, 실행 한도, 세 복합 시나리오와 완료 조건.

## 7. 5~7단계: 기억형 AI(개인화, 장기 기억, RAG)

[ai-assistant/05-long-term-memory-rag.md](ai-assistant/05-long-term-memory-rag.md): 실행에 필요한 정보를 기억에서 보완한다. 기억 유형, 적용 우선순위와 조회 게이트, 동의·유효기간·분리, 구조화된 장기 기억(5단계), 의미 기반 기억과 RAG(6단계), 추천(7단계), 시나리오와 완료 조건.

## 8. 모든 단계에 적용할 것
- **비용·남용 방지**: 로그인 필수, 사용자별 요청 제한(`backend/docs/auth-rate-limit-api.md` 방식 참고), 요청·응답 토큰 상한, 도구 호출 횟수 상한.
- **안전성**: LLM이 실행할 수 있는 도구를 목록으로 제한한다. 장소 이름·리뷰 같은 외부 데이터에 섞인 지시(프롬프트 인젝션)를 따르지 않게 도구 결과는 데이터로만 넘긴다.
- **개인정보**: 위치·대화 내용을 LLM 제공사에 보내는 범위, 서버 저장 여부와 보관 기간을 정하고 개인정보 처리방침에 반영한다. 로그에 대화 원문과 위치를 남기지 않는다.
- **응답 경험**: 스트리밍 여부를 정한다. 시간 초과, 취소, 재시도는 [3-5](ai-assistant/03-tool-execution.md)를 따른다.
- **API 키**: 지금처럼 서버 환경 변수로만 넣고 앱으로 내려보내지 않는다.
- 위 항목을 어떻게 검증하는지는 [9절](ai-assistant/06-evaluation.md)(특히 [9-4](ai-assistant/06-evaluation.md#9-4-안전성과-운영-검증))을 따른다.

## 9. AI 평가와 검증 계획

[ai-assistant/06-evaluation.md](ai-assistant/06-evaluation.md): 모든 단계에 적용한다. 가짜 LLM 자동화 테스트, 실제 모델 평가(일반 테스트와 분리, 명시적으로 실행), 안전성·운영 검증, 단계별 적용표.

## 10. 시작 전 결정할 것
- 1단계 LLM 모델(지금 번역에 쓰는 `gemini-3.1-flash-lite` 재사용 여부, 함수 호출 품질 비교).
- 해석 방식: 구조화된 출력으로 해석한 뒤 서버가 도구를 부를지, 같은 스키마를 Gemini/GPT 함수 호출 기능으로 넘길지([3-3](ai-assistant/01-natural-language-understanding.md)).
- 1단계 지원 언어(제안: 한국어·영어·일본어)와 NLU 목표 값.
- 평가 목표 값([9-3](ai-assistant/06-evaluation.md#9-3-실제-ai-모델-평가), [9-4](ai-assistant/06-evaluation.md#9-4-안전성과-운영-검증)), 평가 데이터셋 규모(의도별·언어별 최소 표본 포함), 평가 실행당 비용 상한, 사용자별·전체 하루 토큰·비용 상한.
- 바꿀 통화 기본값 규칙([3-3](ai-assistant/01-natural-language-understanding.md))과 `달러`·`¥`처럼 겹치는 통화의 기본 해석 규칙.
- 실행 구조 제안 값([3-5](ai-assistant/03-tool-execution.md)): HTTP 요청 하나의 상한 20초, 실행 지시 만료 60초, `requestId` 응답 보관 10분, 자동 재전송 1회, 1단계 요청당 LLM 호출 상한 3회(출력 오류 재요청 포함).
- 주변 검색에서 "걸어서 10분" 같은 도보 시간을 거리로 바꾸는 추정 환산값(제안: 분당 80m, [3-3](ai-assistant/01-natural-language-understanding.md)).
- 쓰기 작업의 `actionId` 중복 방지 기록 위치(3단계 구현 전, [3-5](ai-assistant/03-tool-execution.md) "멱등성"): 일정·면세 저장 형식과 일정 암호화 백업과의 호환성, 앱 강제 종료 때의 중복 방지를 함께 보고 정한다.
- 4단계 계획 방식(계획 틀만 쓸지, 검증된 LLM 계획도 허용할지)과 [6-5](ai-assistant/04-ai-agent.md#6-5-실행-관리) 실행 한도 제안 값, 사용자별 하루 계획 실행 한도, 시나리오 B의 사진 번역 결과를 보고받는 실행 지시 종류와 결과 형식([6-6](ai-assistant/04-ai-agent.md#6-6-복합-명령-시나리오)).
- 장기 기억([7절](ai-assistant/05-long-term-memory-rag.md)): 동의 문구와 버전, 기억 관리 화면 위치, 유효기간 제안 값, 6단계 도입 조건의 목표 값, Embedding 모델과 pgvector 운영 가능 여부.
- 단기 기억 저장 위치와 기간([3-4](ai-assistant/02-short-term-memory.md) 제안: 서버 메모리 TTL, 대화 기록 8턴, 쉬는 시간 30분, 대기 작업 5분, 앱 재실행 때 이어 가지 않음).
- 실행 지시·결과 데이터 계약 확정([3-5](ai-assistant/03-tool-execution.md) 초안). `ErrorResponse`로 보낼 경우의 HTTP 상태와 오류 코드 이름, 정상 응답 `status` 값 목록도 함께 정한다.
- 비로그인 사용자에게 AI 화면을 어떻게 보여 줄지.
- 개발 시작 시점과 범위: 사용자의 명시적인 구현 요청으로 정한다(`AGENTS.md`는 바꾸지 않는다).
