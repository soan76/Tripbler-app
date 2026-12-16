# 입력 검증과 오류

[← 장소 API](../places-api.md)

## 입력 검증

- 좌표는 `BigDecimal`로 받아 `NaN`, `Infinity`, 숫자가 아닌 값을 형식 오류로 막는다.
- 범위 경계값(±90, ±180, 반경 1과 50000)은 허용한다.
- 검증은 Google 호출 전에 끝난다. 실패하면 Google을 호출하지 않는다.

## 오류

모든 오류는 공통 `ErrorResponse`(`timestamp`, `status`, `code`, `message`, `path`) 형식이다.

| 상황 | 상태 | code | message 예 |
| --- | --- | --- | --- |
| 필수 파라미터 없음 | 400 | `INVALID_REQUEST` | `필수 요청 파라미터가 없습니다: lat` |
| 숫자 형식 오류 | 400 | `INVALID_REQUEST` | `요청 파라미터 형식이 올바르지 않습니다.` |
| 범위 밖 위도 | 400 | `INVALID_REQUEST` | `위도는 -90~90 사이여야 합니다.` |
| 범위 밖 경도 | 400 | `INVALID_REQUEST` | `경도는 -180~180 사이여야 합니다.` |
| 범위 밖 반경 | 400 | `INVALID_REQUEST` | `반경은 1~50000m 사이여야 합니다.` |
| 허용하지 않는 `type` | 400 | `INVALID_REQUEST` | `장소 유형은 tourist_attraction 또는 restaurant만 사용할 수 있습니다.` |
| 검색어가 비었거나 100자 초과 | 400 | `INVALID_REQUEST` | `검색어는 공백을 제외하고 1~100자여야 합니다.` |
| 검색 좌표가 하나만 옴 | 400 | `INVALID_REQUEST` | `위도와 경도는 함께 보내야 합니다.` |
| 검색·상세를 토큰 없이 호출 | 401 | `UNAUTHORIZED` | `인증이 필요합니다.` |
| 주변·최근접(차단) 토큰 없음 / 토큰 있음 | 401 / 403 | `UNAUTHORIZED` / `FORBIDDEN` | `인증이 필요합니다.` / `접근 권한이 없습니다.` |
| 검색·상세 사용자별 한도 초과 | 429 | `TOO_MANY_REQUESTS` | `요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.` (`Retry-After` 헤더) |
| 검색·상세 전역 한도(1시간·하루) 초과 | 429 | `TOO_MANY_REQUESTS` | 사용자별 한도 초과와 같은 응답(`Retry-After` 헤더) |
| 상세: Google 404 | 404 | `RESOURCE_NOT_FOUND` | `요청한 장소를 찾을 수 없습니다.` |
| 상세: Google 400(키 문제 아님) | 400 | `INVALID_REQUEST` | `장소 ID가 올바르지 않습니다.` |
| Google 장애, 시간 초과, 키 오류, Google 응답 본문 누락 | 503 | `PLACES_PROVIDER_UNAVAILABLE` | `현재 장소 정보 제공 서비스를 이용할 수 없습니다. 잠시 후 다시 시도해 주세요.` |

- 검색·주변은 입력을 서버에서 먼저 검증하므로 Google 쪽 오류(400 포함)를 모두 503으로 본다.
- 검색·주변에서 Google 200 응답의 본문 자체가 없으면 결과 0건이 아니라 503이다. 본문이 정상 JSON 객체이고 `places`가 없거나 빈 배열이면 결과 0건(`200 []`)이다.
- 상세는 `placeId`가 사용자 입력이라 Google 404·400을 그대로 구분한다. 단, 400이어도 오류 본문의 `reason`이 `API_KEY_INVALID`, `API_KEY_SERVICE_BLOCKED`, `SERVICE_DISABLED`이면 서버 설정 문제이므로 503이다.
- 파라미터 제약(위도, 경도, 반경, `type`) 위반이 여러 개면 메시지를 `, `로 이어서 함께 돌려준다(순서는 보장하지 않음).
