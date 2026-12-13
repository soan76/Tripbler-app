# 개발 안내

[Tripbler](../README.md) 앱을 실행하는 방법과 코드 구조를 정리한 문서입니다. 서버 실행 방법은 [backend/README.md](../backend/README.md)를 참고하세요.

## 실행 방법

### 준비물

- Flutter SDK
- 실행 중인 Tripbler 백엔드 서버([backend/](../backend/))
- Google Maps API 키, Google OAuth 서버 클라이언트 ID

### 설정

**Google Maps 키** (저장소에 포함되지 않음, `.gitignore` 대상)

- Android: `android/local.properties`

  ```properties
  GOOGLE_MAPS_ANDROID_API_KEY=<your-key>
  ```

- iOS: `ios/Flutter/Secrets.xcconfig`

  ```properties
  GOOGLE_MAPS_IOS_API_KEY=<your-key>
  ```

**서버 주소**: `--dart-define=TRIPBLER_API_BASE_URL`로 넘깁니다. 넘기지 않으면 다음 기본값을 씁니다.

- Android: `http://10.0.2.2:8080`. 에뮬레이터에서 개발 PC에 접속할 때 쓰는 주소입니다. 실기기에서는 `TRIPBLER_API_BASE_URL`에 기기에서 접근할 수 있는 서버 주소를 지정하세요.
- iOS, 웹, 데스크톱: `http://localhost:8080`

### 명령어

```bash
flutter pub get
```

```bash
flutter run --dart-define=TRIPBLER_API_BASE_URL=http://<host>:8080 --dart-define=GOOGLE_OAUTH_SERVER_CLIENT_ID=<client-id>
```

```bash
flutter test
```

- 실기기에서 실행할 때는 `<host>`에 서버가 돌아가는 PC의 IP를 넣습니다.
- `google_maps_flutter` 계열 패키지는 `dependency_overrides`로 `packages/`에 내려받아 수정해 씁니다.

## 프로젝트 구조

```
lib
├── main.dart          # ProviderScope로 앱을 감싸고 AuthGate를 연결
├── core               # API 설정(api_config.dart), 네트워크, 테마
├── screens            # 환율, 지도, 번역, 일정, 면세, 설정, 인증, 사용자 화면
├── widgets            # 화면별 위젯
├── providers          # 상태 관리 (Riverpod Notifier)
├── repositories       # 인증 (토큰 재발급, 세션 관리)
├── services           # HTTP, 캐시, 위치, OCR 등
├── domain             # 환율·면세·일정 등의 업무 규칙과 계산
├── presentation       # 차트 데이터 변환
├── crypto             # 암호화폐 기능 모듈
├── models
└── utils
```

- 계층: 화면 → Notifier(상태) → Repository / Service(HTTP, 저장소, OCR).
- 하단 탭 5개(환율 / 지도 / 번역 / 일정 / 면세)는 `TabNotifier`가 관리합니다.
- 인증 요청은 `Authorization` 헤더를 붙여 보내고, 액세스 토큰이 만료되면 Refresh Token으로 재발급을 시도합니다. 요청 도중 다른 계정으로 바뀌면 이전 요청의 결과는 버립니다.
- 암호화폐 서버 계약과 저장 키는 [crypto-ui.md](crypto-ui.md)에 있습니다.
