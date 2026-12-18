# 엔드포인트 계약

[← 장소 API](../places-api.md)

## 공통 응답 형식 (`PlaceResponse`)

```json
{
  "id": "ChIJ...",
  "name": "경복궁",
  "latitude": 37.5796,
  "longitude": 126.977,
  "address": "서울특별시 종로구 사직로 161",
  "rating": 4.6,
  "category": "tourist_attraction",
  "openNow": true,
  "openingHours": null
}
```

- `rating`, `openNow`는 값이 없으면 필드를 빼지 않고 `null`로 내려간다. 검색 API는 항상 `null`이다(아래 비용 참고).
- `name`이 없으면 `"이름 없는 장소"`, `address`가 없으면 `"주소 정보 없음"`이다.
- `name`·`address`는 서버가 제어 문자, 양방향 제어 문자, 폭 없는 공백 같은 보이지 않는 서식 문자를 지워 보낸다(규칙은 AI 집사와 같은 `common/text/DisplayText`, [assistant-api/results.md](../assistant-api/results.md) 6절). 정리 뒤 비면 위 대체 문구를 쓴다. `category`는 Google의 장소 유형 값이라 정리하지 않는다.
- Google 응답에 위치가 없거나, 빈 `location {}`이거나, 위도·경도 중 하나만 있으면 `latitude`, `longitude`는 필드를 빼지 않고 둘 다 `null`로 내려간다. 앱은 이 장소를 목록에는 표시하고 지도 마커와 카메라 범위 계산에서는 뺀다.
- `category`는 Google `primaryType` 값이다.
- `openingHours`는 상세 API에만 있고 검색·주변에서는 항상 `null`이다. 형식과 규칙은 [영업시간](opening-hours.md)에 있다.

## 장소 검색

`GET /api/v1/places/search?query=경복궁&lat=37.5665&lng=126.978`

| 파라미터 | 필수 | 규칙 |
| --- | --- | --- |
| `query` | 예 | 앞뒤 공백류를 지운 뒤 1~100자(코드 포인트 기준) |
| `lat` | 아니오 | -90~90. `lng`와 함께 보내거나 둘 다 생략 |
| `lng` | 아니오 | -180~180. `lat`와 함께 보내거나 둘 다 생략 |

- 앞뒤에서 지우는 공백류: Java 공백(`Character.isWhitespace`), 유니코드 구분자(NBSP U+00A0, U+3000 등), 서식 문자(U+200B, U+FEFF 등). 단, 태그 문자(U+E0020~U+E007F)는 지역 깃발 이모지(예: 스코틀랜드 깃발)의 일부라 지우지 않는다. 가운데 문자는 그대로 둔다.
- 좌표가 있으면 그 지점 반경 **5000m** 안의 결과를 우선한다(`locationBias`). 결과를 이 범위로 제한하지는 않는다.
- 좌표를 생략하면 Google이 요청 IP를 기준으로 결과를 우선한다(IP biasing, `locationBias`·`locationRestriction`이 모두 없을 때의 기본 동작). Tripbler에서는 백엔드가 Google을 호출하므로 사용자 기기가 아니라 **서버의 외부 IP**가 검색 순위에 영향을 줄 수 있다. 근거: [Text Search (New)](https://developers.google.com/maps/documentation/places/web-service/text-search)
- 결과는 최대 20개이고, 없으면 `200 []`이다.

응답: `200 List<PlaceResponse>`

## 주변 장소 (차단 중)

> 외부 접근은 `SecurityConfig`의 `denyAll()`로 막혀 있다. 아래는 코드가 남아 있는 동작이다. 다시 열 때는 로그인과 사용자별 호출 제한을 함께 둔다.

`GET /api/v1/places/nearby?lat=37.5665&lng=126.978&type=restaurant&radius=1500`

| 파라미터 | 필수 | 기본값 | 규칙 |
| --- | --- | --- | --- |
| `lat` | 예 | | -90~90 |
| `lng` | 예 | | -180~180 |
| `type` | 아니오 | `tourist_attraction` | `tourist_attraction` 또는 `restaurant`. 빈 값이면 기본값 |
| `radius` | 아니오 | `1500` | 1~50000(m) |

- Google `places:searchNearby`를 `locationRestriction`(반경 안으로 제한), 최대 20개, `languageCode: "ko"`로 호출한다.
- 응답: `200 List<PlaceResponse>`. 결과가 없으면 `[]`.

## 장소 상세

`GET /api/v1/places/{placeId}`

- 로그인 필요. 사용자별 호출 제한이 있다([호출 제한](rate-limits.md)).
- Google Place Details를 `languageCode=ko`로 호출한다. 평점, 영업 여부, 영업시간을 포함한다(Enterprise 등급). 검색·주변·상세 모두 한국어로 받아 이름·주소 언어가 섞이지 않는다.
- 응답: `200 PlaceResponse`.

## 앱 연동 시 확인할 것

- 검색과 상세 요청에는 `Authorization: Bearer <액세스 토큰>`을 붙인다. 없거나 만료되면 401이다(앱은 재발급 후 다시 시도).
- 429를 받으면 서버 `message`를 보여 주고 로그인 상태는 유지한다.
- 좌표는 둘 다 보내거나 둘 다 생략한다.
- 검색 결과의 `rating`, `openNow`, `openingHours`는 `null`이다. 필요하면 장소를 고른 뒤 상세 API로 다시 조회한다.
