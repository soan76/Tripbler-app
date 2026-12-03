# 시간대 조회 API

지도에서 고른 장소의 좌표를 IANA 시간대 ID로 바꾼다. 앱은 이 ID를 일정에 저장하고(`timeZoneId`), 일정 날짜 기준의 UTC 시차(서머타임 포함)는 앱이 시간대 데이터베이스로 계산한다. 설계: 저장소 루트 `docs/mockups/schedule.md` 3-4, 5-1.

- 서버 안의 오픈 시간대 경계 데이터로 계산한다. **외부 API를 호출하지 않고 키도 없다.**
- 처음에는 Google Time Zone API를 쓰려 했으나 바꿨다(2026-12-03 사용자 결정). Google Maps Platform 약관은 Service Specific Terms가 명시적으로 허용한 경우에만 결과를 저장(캐시)할 수 있게 하는데, 그 약관에 Time Zone API 항목이 없어 결과를 일정에 저장할 근거가 없었다.

## 요청

`GET /api/v1/places/timezone?lat=48.8606&lng=2.3376` (**로그인 필요**, `Authorization: Bearer <액세스 토큰>`)

| 파라미터 | 필수 | 규칙 |
| --- | --- | --- |
| `lat` | 예 | 숫자, -90~90(경계 포함) |
| `lng` | 예 | 숫자, -180~180(경계 포함) |

- ASCII 숫자(0-9)로 된 십진수만 받는다: 부호(`+`/`-`), 소수점, 지수(`e`/`E`, 3자리까지, 예 `1e2`). 앞뒤 공백은 허용한다. `NaN`, `Infinity`, 16진수, 아랍-인도·전각 같은 유니코드 숫자, 빈 값, 32자를 넘는 값, 같은 파라미터를 두 번 보낸 요청은 형식 오류다.
- 인증 규칙은 `SecurityConfig`의 `/api/v1/places/**`(로그인 필요)를 그대로 쓴다. 고정 경로라 장소 상세 `/{placeId}`보다 먼저 선택된다.

## 응답

`200`

```json
{ "timeZoneId": "Europe/Paris" }
```

- `timeZoneId`만 준다. 시차(`rawOffset`·`dstOffset` 같은 값)는 주지 않는다. 시차는 날짜마다 달라질 수 있어(서머타임) 앱이 일정 날짜 기준으로 계산한다.
- ID는 IANA 시간대 데이터베이스 이름이며 서버 JVM에서 `ZoneId`로 해석된다(테스트로 확인). 앱의 `timezone` 패키지 데이터에 그 이름이 있는지는 앱 구현 때 확인한다(없으면 앱이 "모르는 시간대 ID"로 처리, 설계 3-4).
- 경계가 겹치는 지역(분쟁 지역 등)은 이름순 첫 시간대를 준다. 같은 좌표는 늘 같은 결과다.

## 오류

모든 오류는 공통 `ErrorResponse`(`timestamp`, `status`, `code`, `message`, `path`) 형식이다.

| 상황 | 상태 | code |
| --- | --- | --- |
| 좌표 빠짐, 숫자 아님, 범위 밖 | 400 | `INVALID_COORDINATES` (한도를 쓰지 않음) |
| 토큰 없음·만료 | 401 | `UNAUTHORIZED` |
| 시간대 없음: 바다·공해, 북극점 등 해상 시간대(`Etc/GMT±N`)만 나오는 곳, 결과 없음 | 404 | `TIME_ZONE_NOT_FOUND` |
| 사용자별·전역 한도 초과 | 429 | `TOO_MANY_REQUESTS` + `Retry-After`(초) |
| 서버가 시간대 경계 데이터를 불러오지 못함·조회 중 오류 | 502 | `TIME_ZONE_UNAVAILABLE` |

- 메시지: 400 `좌표가 올바르지 않습니다. 위도는 -90~90, 경도는 -180~180 사이의 숫자여야 합니다.`, 404 `이 위치의 시간대를 찾을 수 없습니다.`, 502 `지금은 시간대를 확인할 수 없습니다. 잠시 후 다시 시도해 주세요.`
- 502는 외부 호출이 없어진 뒤에도 계약을 유지하려고 남긴 상태 코드다. 의미는 "서버 쪽 시간대 데이터를 쓸 수 없음"이다.
- 404·502·429 모두 앱은 시간대 없이(기기 시간 기준) 저장할 수 있게 한다(설계 3-4).

### 경계 밖 좌표(바다·극지방)

경계 데이터는 바다까지 덮으며, 바다에서는 경도 15도 간격의 해상 시간대(`Etc/GMT+9` 등)를 준다. 이 값은 실제 생활 시간대가 아니므로 404로 바꾼다. 실측 예(2026f 데이터):

| 좌표 | 데이터 결과 | API 응답 |
| --- | --- | --- |
| 0, -140 (태평양) | `Etc/GMT+9` | 404 |
| 90, 0 (북극점) | `Etc/GMT` | 404 |
| 0, ±180 (날짜변경선) | `Etc/GMT-12` / `Etc/GMT+12` | 404 |
| -90, 0 (남극점) | `Antarctica/McMurdo` | 200 |
| 78.22, 15.65 (스발바르) | `Arctic/Longyearbyen` | 200 |

- 해안 가까운 바다는 육지 시간대 영역에 들어갈 수 있다(경계 데이터가 영해를 포함). 그때는 그 나라 시간대가 나온다.

## 호출 제한

외부 비용은 없지만 조회마다 CPU를 수 ms 쓰므로 반복 호출만 막는다. 장소 검색·상세와 **따로** 센다. 방식은 장소 API와 같다(`docs/places-api.md` "호출 제한": 네 창을 한 번에 판정, 모두 허용될 때만 기록, `Retry-After`는 가장 긴 쪽).

| 사용자 1분 | 사용자 하루(24시간) | 전역 1시간 | 전역 하루(24시간) |
| --- | --- | --- | --- |
| 20회 | 200회 | 2,000회 | 20,000회 |

- 모두 **초기 설정값**이다(`RateLimitBucket.PLACE_TIMEZONE_*`). 앱은 장소를 고를 때 한 번만 부른다.
- 전역 한도는 모든 사용자가 함께 쓰므로 계정 여러 개(전역 1시간은 10개)로 모두를 막을 수 있다. 외부 비용이 없어 전역 한도는 CPU 보호용일 뿐이므로, 운영에서 문제가 되면 값을 올리거나 없애는 것을 검토한다.

## 서버 구현

| 클래스 | 책임 |
| --- | --- |
| `PlaceTimeZoneController` | 좌표 문자열 검사(400), 응답 |
| `PlaceTimeZoneService` | 호출 제한, 해상 시간대 제외(404), 겹칠 때 고르기 |
| `TimeZoneClient` / `TimeshapeTimeZoneClient` | 경계 데이터 불러오기·조회(502) |

- 라이브러리: [Timeshape](https://github.com/RomanIakovlev/timeshape) `net.iakovlev:timeshape:2026f.30`(코드 MIT). 경계 데이터를 JAR 안에 담고 있다(JAR 약 24MB).
- 서버 캐시는 없다. 결과를 서버에 저장하지 않는다.
- 로그: 좌표는 위치 정보이므로 로그·오류 메시지에 넣지 않는다. 400 메시지에도 받은 값을 넣지 않는다.

### 메모리와 시작 시간

- 경계 데이터는 **처음 요청 때 한 번** 불러온다(서버 시작 때가 아님). 시간대를 쓰지 않는 실행·테스트에서 메모리와 시작 시간을 아끼려고 정했다. 그래서 서버를 켠 뒤 첫 요청만 약 2초 더 걸린다. 처음 요청이 여러 개 함께 오면 한 번만 불러오고 나머지는 기다린다.
- 불러오기에 실패하면 502이고, 실패한 시각부터 1분 동안은 다시 불러오지 않고 바로 502를 준다(요청마다 2초씩 다시 읽지 않게). 처리 대상이 아닌 `Error`(`StackOverflowError` 등)로 끝나도 억제 시각은 남긴다(그 요청 자체는 500). 1분 뒤 요청에서 다시 시도한다. 실패에는 Java `Error`도 넣는다: 힙 부족(`OutOfMemoryError`), zstd-jni 네이티브 라이브러리 로드 실패(`UnsatisfiedLinkError`, `ExceptionInInitializerError`), 의존성 버전 충돌(`NoSuchMethodError`) 같은 `LinkageError`. 조회 중 같은 오류도 502다.
- 로그: 실제로 실패한 요청만 ERROR와 원인 스택을 남긴다. 멈춘 1분 동안의 502는 `RetrySuppressedException`으로 던져 `GlobalExceptionHandler`가 DEBUG로만 남긴다(응답은 같은 502 `TIME_ZONE_UNAVAILABLE`).
- 실측(2026-12-03, Windows 개발 PC, Java 17, Gradle 테스트 JVM 최대 힙 512MB, 전체 세계 데이터, `accelerateGeometry` 끔):
  - 불러오기 약 2.0초, 불러온 뒤 GC 후 힙 증가 약 **219MB**. 불러온 뒤 계속 유지된다.
  - 조회: 임의 좌표 1,000회 약 1.0초(평균 약 1ms). 도시 좌표 첫 조회는 JIT 전이라 5~25ms.
- 운영 서버 힙은 이 증가분(약 220MB)을 더해 잡는다. 예: 지금 쓰는 힙 + 256MB 이상. 메모리를 줄여야 하면 영역(경계 상자)이나 시간대 목록으로 범위를 좁혀 불러오는 방법이 있으나, 여행 앱이라 전체 세계를 쓴다.

## 라이선스와 출처 표시

- 경계 데이터: [timezone-boundary-builder](https://github.com/evansiroky/timezone-boundary-builder)(OpenStreetMap 기반), **ODbL**(Open Data Commons Open Database License). Timeshape 코드는 MIT.
- ODbL은 데이터베이스로 만든 결과(Produced Work, 여기서는 앱이 받는 시간대 ID)를 공개적으로 쓸 때 출처 표시를 요구한다. 앱의 오픈소스 라이선스·앱 정보 화면에 다음을 넣는다(앱 작업, 미구현):
  - "시간대 데이터: timezone-boundary-builder, © OpenStreetMap contributors, ODbL 1.0 (opendatacommons.org/licenses/odbl/)"
- 서버는 데이터베이스 자체를 배포하지 않는다(서버 안에서만 씀). 서버 JAR를 외부에 배포하게 되면 ODbL의 데이터베이스 배포 조건을 다시 확인한다.
- 일정마다 시간대 ID 하나를 저장하는 것은 데이터베이스의 일부 추출이 아니라 결과 사용이다. 법률 검토를 거친 판단은 아니다.

## 데이터 갱신

버전은 `경계 데이터 버전.라이브러리 배포 번호`다(예: `2026f.30` = timezone-boundary-builder 2026f). `build.gradle`에 고정한다.

1. Maven Central의 `net.iakovlev:timeshape` 최신 버전과 timezone-boundary-builder 릴리스 내용(새·바뀐 시간대)을 확인한다. 시간대 경계가 바뀌는 일은 드물어 몇 달에 한 번 확인하면 된다.
2. `build.gradle`의 버전을 올린다.
3. `./gradlew test --tests "*TimeshapeTimeZoneDataTest"`로 대표 좌표 결과와 JVM 해석 가능 여부를 확인한다. 새 시간대 ID가 생겼으면 서버 JDK의 시간대 데이터(JDK 업데이트 또는 `tzupdater`)와 앱 `timezone` 패키지 데이터가 그 ID를 아는지 함께 확인한다.
4. 메모리·불러오기 시간이 크게 바뀌지 않았는지 위 실측 방법으로 다시 잰다.
5. 이 문서의 버전·실측값을 고친다.

## 검증

```powershell
.\gradlew.bat test --tests "com.tripbler.backend.place.*"
```

- `PlaceTimeZoneControllerTest`: 실제 `SecurityConfig`로 200·401, 좌표 오류 400(한도 안 씀), 404·429(`Retry-After`)·502, `/{placeId}`로 가지 않음
- `PlaceTimeZoneServiceTest`: 해상 시간대 제외·404, 겹칠 때 이름순, 사용자 한도 429와 장소 검색 한도와 따로 세기
- `TimeshapeTimeZoneClientTest`: 한 번만 불러오기, 실패(예외와 Java `Error`) 시 502와 실패 시각 기준 1분 재시도 억제, 잡지 않는 `Error`도 억제, 멈춘 동안은 `RetrySuppressedException`(대역)
- `GlobalExceptionHandlerRetrySuppressedTest`: 재시도 억제 502는 ERROR 로그 없음, 실제 실패 502는 ERROR와 원인
- `TimeshapeTimeZoneDataTest`: 실제 경계 데이터로 대표 도시·바다·극지방·날짜변경선
