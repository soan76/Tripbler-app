# Tripbler 프로젝트 지침

## 목적과 범위
- Tripbler는 환율·지도·번역 등 여행 도구를 연결하는 Flutter 앱이다. 상태 관리는 기존 Riverpod(`flutter_riverpod` 3) 구조를 따른다.
- 이 지침은 앱(저장소 루트, `backend/` 제외)에 적용한다. 연동 백엔드는 같은 저장소의 `backend/`(Spring Boot, git subtree)이며, 수정 시 `backend/AGENTS.md`와 API 계약을 확인한다.
- 백엔드는 `backend/`에서만 수정한다. 예전 별도 저장소(`soan76/Tripbler-backend`, 로컬 `../tripbler-backend`)는 보관용이다.
- 현재 구현 여부는 코드로 확인한다. AI 채팅 화면은 지웠다(2026-11-28). AI 집사는 1단계(대화 에이전트, `docs/ai-assistant-roadmap.md`)만 구현했으며, 2단계 이후는 별도 구현 요청 없이 실행하지 않는다.

## 작업 원칙
- 요청 범위에 필요한 최소 변경을 수행하고, 기존 사용자 변경과 무관한 기능은 보존한다.
- 화면은 표시와 사용자 입력을 담당하고, 상태·업무 처리·API 호출은 기존 Notifier, Repository, Service의 책임에 맞춰 배치한다.
- 국가 통화와 암호화폐의 데이터/API 로직은 분리한다. 화면에서는 공통 표시 모델, CurrencyRow, CurrencyIcon, 공통 차트를 재사용한다.
- 로딩·빈 결과·실패 상태를 구분한다. 갱신 실패 시 유효한 마지막 성공값과 원래 갱신 시각을 유지하고, 오래된 값임을 알린다.
- 비동기 응답은 화면 제거·요청 변경 후 반영되지 않게 한다. Timer와 소유한 리소스는 정리한다.
- API 키·토큰·개인정보는 코드, 로그, 문서에 노출하지 않는다. API 계약이나 의존성 변경은 필요한 범위로 제한한다.
- 설명과 작업 결과는 한국어로 간결하게 작성하고, 구현 완료·계획·미검증을 구분한다.

## 파일 구성
- 코드, 테스트, 설계 문서, 설정 등 직접 관리하는 모든 파일은 줄 수와 상관없이 책임별로 구성한다. 새로 만들 때부터 적용한다.
- 나누는 기준은 책임(상태, 업무 처리, 화면 조각, Service 등)이다. 서로 다른 이유로 바뀌거나 따로 읽고 테스트할 수 있는 내용이 한 파일에 섞여 있으면 짧은 파일이라도 나눈다.
- 줄 수를 줄이기 위한 분리나 모듈화는 하지 않는다. 함께 바뀌고 함께 읽히는 내용, 나누면 다른 곳에 넘기기만 하는 얇은 파일이나 클래스가 생기는 경우, 한 가지를 고치려고 여러 파일을 오가게 되는 경우에는 나누지 않는다.
- 코드 파일이 400줄을 넘으면 책임이 섞였는지 점검한다. 400줄은 점검 신호이며 반드시 나눠야 하는 상한이 아니다. 책임이 하나뿐이면 나누지 않고 그 이유를 보고한다.
- 이번 작업에서 만들거나 크게 바꾸는 파일은 같은 작업에서 나눈다. 요청 범위 밖의 기존 파일은 바로 나누지 않고 분리를 제안한다.
- 코드를 나눌 때는 동작과 공개 이름을 바꾸지 않고, 분리 전후 같은 테스트로 확인한다.
- 문서를 나눌 때는 원래 파일을 목차로 남기고 세부 내용을 책임별 파일로 옮긴다(예: `docs/voice-translation.md`). 같은 내용은 한 곳에만 적고 링크하며, 빠진 내용과 깨진 링크가 없는지 확인한다.
- 생성 파일, `packages/`, 도구가 위치나 형식을 정한 파일은 제외한다.

## 자기 검증 규칙
- 수정 전 호출부, 관련 모델/API, 기존 테스트를 확인하고 요구사항별 완료 조건을 정한다.
- Dart 변경 파일에 `dart format <변경 파일>`을 실행하고, `flutter analyze --no-pub <변경 파일 또는 디렉터리>`로 정적 분석한다.
- 동작 변경은 관련 `flutter test --no-pub <테스트 경로>`로 검증한다. 버그 수정은 재현 조건과 회귀 방지를 확인하며, 영향이 넓으면 검증 범위를 넓힌다.
- 비동기·캐시 변경은 지연/실패, 재요청, 기간·통화 변경, 화면 제거를 확인한다. 차트 변경은 축·단위·툴팁과 터치 종료 후 3초 유지 동작을 확인한다.
- UI 변경은 가능한 경우 작은 화면, 긴 텍스트, 선택 상태를 확인한다. 문서만 변경하면 내용·경로·변경 내역을 검토하고 앱 테스트는 생략할 수 있다.
- 완료 전 `git diff --check`와 변경 파일 목록을 확인한다. 새 파일도 직접 읽어 누락·오타·요청 외 변경을 점검한다.
- 최종 보고에는 변경 내용, 실제 실행한 검증과 결과, 남은 제한을 적는다. 실행하지 않은 테스트나 실제 외부 API 호출을 성공했다고 표현하지 않는다.

## 서브에이전트 사용
- 서브에이전트 역할 정의는 `.claude/agents/`에 있다. 서브에이전트를 쓸 수 없는 도구에서는 같은 역할과 순서를 메인 에이전트가 직접 따른다.
- 코드 점검(버그, 규칙 위반, 성능 문제)은 `code-inspector` 서브에이전트에게 맡긴다. 기능 구현이나 수정이 끝나면 점검을 요청받지 않아도 `code-inspector`로 점검한다.
- `code-inspector`가 보고한 버그, 규칙 위반, 성능 문제는 사용자에게 알리고, 수정은 사용자가 요청할 때 진행한다.
- 버그 수정, 문제 해결, 속도·효율 개선은 `code-fixer` 서브에이전트에게 맡긴다. `code-inspector` 보고서를 바탕으로 수정할 때는 보고서 내용을 그대로 `code-fixer`에게 전달한다.
- `code-fixer`에게는 보고서와 함께 사용자가 고른 항목을 지정해서 전달한다.
- `code-fixer`가 끝나도 바로 재점검하지 않는다. 사용자가 요청한 수정을 모두 마친 뒤 처리 결과를 모아 `code-inspector`에게 한 번에 전달해 재점검한다.
- 파일 한두 곳의 몇 줄짜리 수정과 주석·문구 수정은 메인 에이전트가 직접 고치고, 관련 테스트와 정적 분석만 실행한다. 이때는 `code-fixer`와 `code-inspector`를 쓰지 않으며, 이 항목이 위의 맡기기·점검 규칙보다 우선한다.
- 화면·위젯의 디자인과 사용성 개선은 `design-improver` 서브에이전트에게 맡긴다. 디자인 작업이 끝나면 `code-inspector`로 점검한다.
- 화면이나 위젯이 새로 생기거나 바뀌는 구현은 다음 순서로 진행한다.
  1. 메인 에이전트가 기능(상태·로직·API 연결)과 기본 화면을 구현한다.
  2. `design-improver`가 바뀐 화면의 디자인과 사용성을 다듬는다.
  3. `code-inspector`로 전체를 점검하고 결과를 보고한다.
- 화면 변경이 없는 구현(로직, API, 테스트만 바꾸는 경우)은 `design-improver`를 쓰지 않는다.

## 명령어
```bash
flutter pub get
flutter run --dart-define=TRIPBLER_API_BASE_URL=http://<host>:8080 --dart-define=GOOGLE_OAUTH_SERVER_CLIENT_ID=<id>
flutter test --no-pub test/providers/exchange_swr_test.dart   # 테스트 파일 하나
flutter test --no-pub --plain-name "<테스트 이름>" <파일>       # 테스트 케이스 하나
```
- `TRIPBLER_API_BASE_URL`이 없으면 `ApiConfig.baseUrl`은 Android 에뮬레이터에서 `http://10.0.2.2:8080`, 그 외에는 `http://localhost:8080`을 쓴다.
- Google Maps 키: Android는 `android/local.properties`의 `GOOGLE_MAPS_ANDROID_API_KEY`, iOS는 `ios/Flutter/Secrets.xcconfig`에서 읽는다.
- `google_maps_flutter*`와 `flutter_tts` 패키지는 `dependency_overrides`로 `packages/`에 내려받아 수정해 쓴다(정적 분석 제외). pub 캐시가 아니라 이 폴더에서 고친다.
- 백엔드 빌드·테스트는 `backend/`에서 `./gradlew` 명령으로 실행한다(`backend/AGENTS.md` 참고).
- 예전 백엔드 저장소에도 반영하려면 루트에서 `git subtree push --prefix=backend https://github.com/soan76/Tripbler-backend.git main`을 실행한다. 사용자가 요청할 때만 한다.

## 아키텍처

### 서버 연동
외부 서비스(환율, 암호화폐 시세, 장소, 번역)는 모두 백엔드 뒤에 있다. 앱은 외부 API 키를 갖지 않고 Tripbler 서버의 `/api/v1/...`만 호출한다. 엔드포인트 경로는 `lib/core/config/api_config.dart`에 모여 있다. OCR은 기기에서 실행하고(`lib/services/ocr_service.dart`, `google_mlkit_text_recognition`), 인식된 텍스트만 번역 API로 보낸다.

### 앱 구조
- `main.dart`의 `buildAppScope`가 앱을 `ProviderScope`로 감싼다(자동 재시도 끔). 상태는 `NotifierProvider`와 불변 `XState`/`XNotifier`(예: `AuthNotifier`, `ExchangeNotifier`, `CryptoNotifier`)로 두고, 화면은 `ConsumerWidget`에서 `ref.watch`로 읽고 `ref.read(xProvider.notifier)`로 호출한다. 상태 간 의존은 `ref.listen`으로 잇고, Service는 provider로 주입해 테스트에서 override한다. `ExchangeDisplayNotifier`는 `ExchangeNotifier`(국가 통화)와 `CryptoNotifier`를 합쳐 하나의 통화 목록을 만들며, 화면은 `exchangeDisplayViewProvider`로 읽는다. `AuthGate`가 인증 화면과 `MainScreen` 중 무엇을 보여줄지 정한다.
- 화면 이동: `TabNotifier`가 하단 탭 5개(환율 0 / 지도 1 / 번역 2 / 일정 3 / 면세 4)를 관리하며, 앱을 켜면 환율 탭부터 보인다. 인덱스 `-1`은 홈(하단 메뉴 AI 버튼)이며 AI 집사 화면(`AssistantScreen`, 상태는 `lib/providers/assistant/`)이다. 선택된 탭을 다시 누르면 화면을 유지하고 메뉴만 접으며, 홈 이동은 AI 버튼으로 한다.
- 계층: 화면 → Notifier(상태) → Repository(인증) / Service(HTTP, 저장소, OCR). 환율 계산은 `lib/domain/exchange/`, 차트 데이터 변환은 `lib/presentation/charts/`에 있다.
- `lib/crypto/`는 독립된 기능 모듈(models/providers/services/widgets)이다. 서버 계약과 저장 키(`crypto.selected.v1`, `crypto.catalog.v1`, `exchange.displayOrder.v1`)는 `docs/crypto-ui.md`에 있다. 지원 코인 목록은 서버에서 받으므로 코드에 하드코딩하지 않는다.
- 시세 데이터는 저장값을 먼저 보여주고 다시 조회하는 방식(stale-while-revalidate)이다(`test/providers/exchange_swr_test.dart`, `test/crypto/market_swr_test.dart` 참고). `exchange_rate_cache_service.dart` / `market_snapshot_store.dart` / `chart_snapshot_store.dart`로 캐시하며, 서버의 `stale`/`fetchedAt`을 화면까지 유지해야 한다.
- 인증: `auth_http_client.dart`가 `Authorization` 헤더를 붙여 요청한다. 액세스 토큰 인증이 실패하면 `AuthNotifier`가 `AuthRepository.refreshAccessToken()`으로 재발급을 시도한다. 토큰은 `token_storage_service.dart`를 통해 `flutter_secure_storage`에 저장한다.
