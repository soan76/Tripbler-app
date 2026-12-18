# Tripbler 백엔드 지침

## 목적과 범위
- Tripbler 여행 앱의 Spring Boot 4.1 / Java 17 API 서버다(PostgreSQL, JPA, Spring Security JWT).
- 이 폴더는 Tripbler-app 저장소의 `backend/`(git subtree)이며, 백엔드 수정은 여기서 한다. git 명령은 저장소 루트(`..`)에서 실행한다.
- 연동 클라이언트는 저장소 루트(`..`)의 Flutter 앱이다. API 계약(경로, 요청·응답 필드)을 바꾸면 앱의 `../lib/core/config/api_config.dart`와 호출부도 함께 확인한다.
- 설명과 작업 결과는 한국어로 간결하게 작성하고, 구현 완료·계획·미검증을 구분한다. 실행하지 않은 테스트나 실제 외부 API 호출을 성공했다고 표현하지 않는다.

## 테스트 규칙
- 동작을 바꾸면 관련 테스트를 실행해 검증한다. 영향이 넓으면 `./gradlew test`까지 범위를 넓힌다.
- 버그를 고치면 가능한 경우 재현 테스트를 추가한다.
- 새 기능에는 성공 경우와 주요 실패 경우의 테스트를 함께 추가한다. 컨트롤러는 HTTP 상태와 오류 응답, 서비스는 업무 규칙과 예외를 확인한다.
- 외부 API는 테스트에서 실제로 호출하지 않고 대역으로 대체한다.
- 테스트가 없는 코드를 바꾸면 최소한 `./gradlew compileJava`를 실행하고, 테스트가 없다고 보고한다.

## 서브에이전트 사용
- 서브에이전트 역할 정의는 `.claude/agents/`에 있다. 서브에이전트를 쓸 수 없는 도구에서는 같은 역할과 순서를 메인 에이전트가 직접 따른다.
- 코드 점검(버그, 규칙 위반, 성능 문제)은 `code-inspector` 서브에이전트에게 맡긴다. 기능 구현이나 수정이 끝나면 점검을 요청받지 않아도 `code-inspector`로 점검한다.
- `code-inspector`가 보고한 버그, 규칙 위반, 성능 문제는 사용자에게 알리고, 수정은 사용자가 요청할 때 진행한다.
- 버그 수정, 문제 해결, 속도·효율 개선은 `code-fixer` 서브에이전트에게 맡긴다. `code-inspector` 보고서를 바탕으로 수정할 때는 보고서 내용을 그대로 `code-fixer`에게 전달한다.
- `code-fixer`에게는 보고서와 함께 사용자가 고른 항목을 지정해서 전달한다.
- `code-fixer`가 끝나도 바로 재점검하지 않는다. 사용자가 요청한 수정을 모두 마친 뒤 처리 결과를 모아 `code-inspector`에게 한 번에 전달해 재점검한다.
- 파일 한두 곳의 몇 줄짜리 수정과 주석·문구 수정은 메인 에이전트가 직접 고치고, 관련 테스트와 컴파일만 실행한다. 이때는 `code-fixer`와 `code-inspector`를 쓰지 않으며, 이 항목이 위의 맡기기·점검 규칙보다 우선한다. 단, 아래 보안 점검 대상을 바꾸는 수정은 크기와 상관없이 작은 수정으로 보지 않는다.
- 인증·토큰, 회원·계정 복구, 소셜 로그인, 파일 업로드, `SecurityConfig`·`WebConfig`를 바꿨으면 `code-inspector`와 함께 `security-reviewer`로 보안 점검한다. 보고된 취약점은 사용자에게 알리고, 수정은 사용자가 요청할 때 보고서를 `code-fixer`에게 전달해 진행한 뒤 `security-reviewer`로 다시 점검한다.

## API 규칙
- 경로는 `/api/v1/<기능>` 형식을 따른다. 컨트롤러는 요청과 응답만 다루고, 업무 처리는 서비스, 외부 호출은 `*Client`에 둔다.
- 요청 본문은 DTO로 받고 `@Valid`와 검증 어노테이션으로 입력을 검사한다. 엔티티를 요청이나 응답으로 직접 쓰지 않는다.
- 업무 오류는 `BusinessException`과 `ErrorCode`로 던져 `ErrorResponse` 형식(`timestamp`, `status`, `code`, `message`, `path`)으로 응답한다.
- 새 엔드포인트의 인증 필요 여부를 정하고 `SecurityConfig`에 반영한다. 인증 없이 열 때는 이유를 보고한다.
- 응답 필드를 지우거나 이름·타입을 바꾸면 앱이 깨질 수 있다. 가능하면 필드 추가로 해결하고, 필요하면 앱의 변경 내용과 적용 순서를 함께 보고한다.

## 파일 구성
- 코드, 테스트, 설계 문서, 설정 등 직접 관리하는 모든 파일은 줄 수와 상관없이 책임별로 구성한다. 새로 만들 때부터 적용한다.
- 나누는 기준은 책임(검증, 업무 규칙, 외부 호출, 변환 등)이다. 서로 다른 이유로 바뀌거나 따로 읽고 테스트할 수 있는 내용이 한 파일에 섞여 있으면 짧은 파일이라도 나눈다.
- 줄 수를 줄이기 위한 분리나 모듈화는 하지 않는다. 함께 바뀌고 함께 읽히는 내용, 나누면 다른 곳에 넘기기만 하는 얇은 파일이나 클래스가 생기는 경우, 한 가지를 고치려고 여러 파일을 오가게 되는 경우에는 나누지 않는다.
- 코드 파일이 400줄을 넘으면 책임이 섞였는지 점검한다. 400줄은 점검 신호이며 반드시 나눠야 하는 상한이 아니다. 책임이 하나뿐이면 나누지 않고 그 이유를 보고한다.
- 이번 작업에서 만들거나 크게 바꾸는 파일은 같은 작업에서 나눈다. 요청 범위 밖의 기존 파일은 바로 나누지 않고 분리를 제안한다.
- 코드를 나눌 때는 API 계약과 동작을 바꾸지 않고, 분리 전후 같은 테스트로 확인한다.
- 문서를 나눌 때는 원래 파일을 목차로 남기고 세부 내용을 책임별 파일로 옮긴다(예: `../docs/voice-translation.md`). 같은 내용은 한 곳에만 적고 링크하며, 빠진 내용과 깨진 링크가 없는지 확인한다.
- 생성 파일과 도구가 위치나 형식을 정한 파일은 제외한다.

## 명령어
```bash
./gradlew bootRun
./gradlew build
./gradlew test
./gradlew test --tests "com.tripbler.backend.common.cache.TimeoutFallbackCacheTest"
./gradlew test --tests "*RefreshTokenServiceTest.someMethod"
```
- 실제 외부 API를 부르는 측정 테스트(`@Tag("live")`)는 `./gradlew test`에서 빠지고 `./gradlew liveTest`로만 돈다(유료 호출, 사용자 승인 뒤에만 실행).
- `src/main/resources/application.properties`에는 DB, JWT, 메일, CoinGecko 설정이 있다. 실행에는 PostgreSQL이 필요하다.
- `bootRun`은 `backend/.env`(Git 제외)의 값을 환경 변수로 읽는다(터미널 값 우선, 테스트·배포 jar 제외).
- Google 키는 이 파일에 없고 **환경 변수로 넣는다**. Spring 규칙에 따라 속성 이름이 다음 환경 변수에 대응한다.

  | 속성 | 환경 변수 |
  | --- | --- |
  | `google.places.api-key` | `GOOGLE_PLACES_APIKEY` |
  | `google.translation.api-key` | `GOOGLE_TRANSLATION_APIKEY` |
  | `google.oauth.client-id` | `GOOGLE_OAUTH_CLIENTID` |
  | (글·줄별·사진 번역, AI 집사, Gemini) | `GEMINI_API_KEY` |
  | (글·사진 번역, GPT) | `OPENAI_API_KEY` |
  | `schedule-backup.encryption.keys` / `.active-key-version` (일정 서버 백업 키) | `SCHEDULE_BACKUP_ENCRYPTION_KEYS` / `SCHEDULE_BACKUP_ACTIVE_KEY_VERSION` |

## 아키텍처

| 기능 | 패키지 (`com.tripbler.backend.*`) | 외부 서비스 |
| --- | --- | --- |
| 국가 통화 환율 + 기간별 시세 | `exchange` | Frankfurter (최신 환율만 대체 출처 fawazahmed0 currency-api) |
| 암호화폐 시세 + 기간별 시세 | `crypto` | CoinGecko |
| 장소 검색·상세(로그인 필요, 사용자별 호출 제한) / 주변 장소(외부 접근 차단) | `place` | Google Places |
| 좌표 → 시간대 ID(로그인 필요, 호출 제한) | `place` | 없음(서버 안 경계 데이터, Timeshape·ODbL) |
| 텍스트 번역(모델 선택·자동, 계약은 `docs/translation-text-api.md`) / 찍기 모드 줄별 번역·한글 발음(로그인 필요, 사용자·IP별 호출 제한) | `translation` | Gemini·GPT / Google Translation(줄별은 Gemini, 실패하면 Google) |
| 사진 번역: 사진+문단 multipart, 가격 확정(로그인 필요, 호출 제한, 임시 파일·로그 비저장) | `translation` | Gemini, 빠진 문단은 GPT |
| 인증, 회원, 구글 계정 연동, 프로필 이미지 | `auth`, `user` | 인증 코드 메일은 Gmail SMTP |
| 일정 서버 백업: 동의·목록·만들기(최근 3개)·내려받기·삭제(로그인 필요, 사용자별 호출 제한, 원문 AES-256-GCM 암호화, 탈퇴 시 삭제) | `schedule` | 없음 |
| 입국 면세 규칙(공개, 값은 `resources/duty-free/*.json`, 환율 없음) | `dutyfree` | 없음(법령 원문을 사람이 확인) |
| AI 집사 1단계: 메시지·취소·대화 삭제(로그인 필요, 사용자별·전체 호출 제한, 대화는 메모리 30분, 계약 `docs/assistant-api.md`) | `assistant` | Gemini(해석·답변), 도구는 기존 장소·환율·시세·번역 서비스 |

기능 패키지마다 `controller → service → client` 구조다. `*Client` 인터페이스와 외부 서비스별 구현체(예: `FrankfurterExchangeRateClient`)가 있고, `dto/`에 API 응답과 외부 응답 형식을 둔다. 외부 API 키는 서버에만 두며 앱으로 내려보내지 않는다. 공통 요소는 `common/`에 있다.
- `common/cache/TimeoutFallbackCache` + 기능별 `*ResponseCache`: 메모리 TTL 캐시. **외부 제공자의 일시적 장애(시간 초과, 연결 실패, 429·5xx)일 때만** 마지막 캐시 값을 `stale: true`와 원래 `fetchedAt`으로 돌려준다(`common/cache/ProviderFailures`). 다른 오류는 성공으로 바꾸지 않는다. TTL, 허용 기간, 키 개수 제한, 15초 재시도 억제는 `docs/market-network-resilience.md`에 있다.
- `common/chart/HistoryDownsampler`: 기간별 시세 엔드포인트는 `maxPoints`(기본 300, 16~1000)를 받는다. 응답할 때만 샘플링하며 첫·마지막 점과 구간별 최저·최고점을 보존한다.
- `common/exception`: `BusinessException` + `ErrorCode` → `GlobalExceptionHandler` → `ErrorResponse`. 외부 서비스 실패는 전용 예외(`ExchangeProviderException`, `PlacesProviderException`, `TranslationProviderException`)를 쓴다. 실패 뒤 재시도를 멈춘 동안의 응답은 `RetrySuppressedException`으로 던져 요청마다 ERROR를 남기지 않는다.
- `common/config/SecurityConfig`: JWT 액세스 토큰을 쓰는 OAuth2 리소스 서버. 리프레시 토큰은 DB(`auth/RefreshToken`)에 저장하고, 인증 없이 열리는 엔드포인트는 여기서 지정한다.
- 추가 API 설명: `docs/crypto-history-api.md`, `docs/places-api.md`(장소 API 계약, 호출 제한, 필드 마스크 비용 등급, 오류 기준, 상세 영업시간 계약), `docs/places-timezone-api.md`(시간대 조회 계약, 바다 처리, 메모리 실측, ODbL 출처 표시, 데이터 갱신 절차), `docs/auth-logout-api.md`(로그아웃 계약: Refresh Token 본문, 일치하는 토큰만 폐기), `docs/auth-rate-limit-api.md`(공개 인증 API 요청 제한 429·`Retry-After`, 인증코드 5회 오답 폐기), `docs/translation-lines-api.md`(찍기 모드 줄별 번역·발음·가격 원화 계약, 호출 제한, Gemini 연동), `docs/translation-photo-api.md`(사진 번역 계약, 한도·오류, Gemini·GPT 번역·가격 확정 규칙, Tripbler 쪽 비저장 범위와 제공업체 보관 구분), `docs/schedule-backup-api.md`(일정 서버 백업 계약, 한도·오류, 암호화, 키 만들기·등록·보관·교체 절차), `docs/duty-free-rules-api.md`(면세 규칙 계약, 값별 법령 출처·확인 못 한 값, 값 갱신 절차), `docs/assistant-api.md`(AI 집사 1단계 계약, `assistant` 패키지), `docs/deployment-proxy.md`(리버스 프록시를 둘 때 본문 버퍼링·`client_body_timeout`·`client_max_body_size`·`Content-Length` 유지, Tomcat swallow를 프록시에서 막는 이유, 미적용).
