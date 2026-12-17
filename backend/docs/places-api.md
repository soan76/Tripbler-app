# 장소 API

Google Places API (New)를 서버에서 호출해 장소 정보를 돌려준다. Google API 키는 서버에만 있고 앱으로 내려보내지 않는다.

| 엔드포인트 | 인증 | 용도 |
| --- | --- | --- |
| `GET /api/v1/places/search` | **로그인 필요** | 검색어로 장소 검색 |
| `GET /api/v1/places/{placeId}` | **로그인 필요** | 장소 상세 |
| `GET /api/v1/places/timezone` | **로그인 필요** | 좌표 → 시간대 ID. 계약·한도는 `docs/places-timezone-api.md` |
| `GET /api/v1/places/nearby` | **차단** (모든 요청 거절) | 좌표 주변 장소 목록. 앱이 쓰지 않아 외부 접근을 막고 코드만 남겨 둠 |
| ~~`GET /api/v1/places/nearest`~~ | **차단** | 최근접 장소. 코드를 삭제함(2026-11-13) |

인증 규칙은 `SecurityConfig`에 있다. `nearby`·`nearest`의 `denyAll()`이 `/api/v1/places/**` 인증 규칙보다 앞에 있어야 한다. 늦게 오면 로그인 사용자의 `/nearby`는 주변 핸들러에, `/nearest`는 상세 핸들러(`placeId = "nearest"`)에 닿아 Google을 호출할 수 있다. 차단 경로는 토큰이 없으면 401, 있으면 403이다(GET·HEAD 모두).

## 변경할 내용으로 찾기

| 문서 | 담당 범위 |
| --- | --- |
| [엔드포인트 계약](places-api/endpoints.md) | 공통 응답(`PlaceResponse`), 검색·주변·상세 요청과 응답, 앱 연동 |
| [영업시간](places-api/opening-hours.md) | `openingHours` 형식, 계산 규칙, 정보 부족 처리, 카드 문구 |
| [호출 제한](places-api/rate-limits.md) | 사용자별·서버 전체 한도, 남용 위험, 배포 전 조건 |
| [Google 호출](places-api/google.md) | Google 검색 요청, 필드 마스크와 비용 등급, 타임아웃 |
| [입력 검증과 오류](places-api/errors.md) | 입력 검증 규칙, 상태 코드와 오류 응답 |

규칙을 바꿀 때는 담당 문서만 고치고, 다른 문서에서는 링크로 참조한다.

## 검증

```powershell
.\gradlew.bat test --tests "com.tripbler.backend.place.*" --tests "*SecurityConfigTest"
```

Google 호출은 `MockRestServiceServer`와 로컬 HTTP 서버로 대체하므로 실제 API 키와 외부 네트워크 없이 검증한다.
- `GooglePlacesClientTest`: Google 요청 본문·헤더(필드 마스크), 응답 변환, 오류별 예외, 타임아웃 연결
- `OpeningHoursCalculatorTest`: 영업시간 계산 규칙, 정보 부족, 모순된 값, 시간대와 서머타임
- `PlaceControllerTest`: 입력 검증, 상태 코드, 오류 응답
- `PlaceControllerSecurityTest`: 실제 `SecurityConfig`로 검색 401과 나머지 공개 API 확인
