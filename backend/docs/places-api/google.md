# Google 호출

[← 장소 API](../places-api.md)

## Google 검색 요청

`POST https://places.googleapis.com/v1/places:searchText`

```json
{
  "textQuery": "경복궁",
  "languageCode": "ko",
  "pageSize": 20,
  "locationBias": {
    "circle": {
      "center": { "latitude": 37.5665, "longitude": 126.978 },
      "radius": 5000.0
    }
  }
}
```

- 좌표가 없으면 `locationBias` 필드 자체를 보내지 않는다(`null`도 보내지 않는다).
- 키는 `X-Goog-Api-Key` 헤더로 보낸다.

## 비용 (필드 마스크)

Google은 요청한 필드 중 가장 높은 등급으로 과금한다. `rating`, `currentOpeningHours`는 Enterprise 등급이다.

| 엔드포인트 | 필드 마스크 | 등급 |
| --- | --- | --- |
| 검색 | `places.id,places.displayName,places.location,places.formattedAddress,places.primaryType` | Pro |
| 주변(차단 중) | 위 필드 + `places.rating,places.currentOpeningHours.openNow` | Enterprise |
| 상세 | `id,displayName,location,formattedAddress,rating,primaryType,currentOpeningHours.openNow` | Enterprise |

상세는 영업시간 필드 네 개를 더할 예정이며(구현 전, [영업시간](opening-hours.md)) 등급은 Enterprise 그대로다.

검색은 평점과 영업 여부를 요청하지 않는다. 필요하면 선택한 장소만 상세 API로 조회한다.

검색과 상세의 반복 호출은 [호출 제한](rate-limits.md)으로 막는다. 캐시는 없으므로 한도 안의 호출은 그대로 유료 호출이 된다.

## 타임아웃

Google 호출은 연결 2초, 읽기 5초 제한이 있다. 앱의 장소 요청 제한 시간(8초)보다 먼저 503으로 끝나도록 정한 값이다.

- 읽기 제한은 응답 전체 시간이 아니라 데이터를 기다리는 구간마다 걸린다. Google 응답은 작아 보통 한 번에 오므로 대개 7초 안에 끝나지만, 응답이 조금씩 끊겨 오면 합계가 7초(드물게 앱의 8초)를 넘을 수 있다. 전체 시간을 강제하지 않기로 했다(2026-11-12).
