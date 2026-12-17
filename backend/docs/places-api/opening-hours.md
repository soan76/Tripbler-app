# 영업시간

[← 장소 API](../places-api.md)

## 영업시간 (`openingHours`)

2026-12-16 사용자 결정, 같은 날 서버와 앱 상세 카드에 구현했다. AI 집사([assistant-api.md](../assistant-api.md))도 같은 값을 쓴다(집사는 구현 전).

- 상세 API 응답에 `openingHours`가 있다. 기존 필드(`openNow` 포함)는 그대로다. 검색·주변 응답에서는 항상 `null`이다.
- 값은 기존 상세 조회 한 번으로 받는다. 영업시간만을 위한 Google 재호출, 다른 API 호출, 인터넷 검색은 하지 않는다.
- 요일별 전체 영업시간표는 추후 구현한다. 그때까지 `periods` 원본은 앱으로 보내지 않는다.

### Google 요청 필드

상세 필드 마스크에 아래 네 개가 들어 있다. 검색·주변 마스크는 그대로다.

`currentOpeningHours.nextCloseTime,currentOpeningHours.nextOpenTime,currentOpeningHours.periods,timeZone.id`

| 필드 | 쓰는 곳 |
| --- | --- |
| `openNow`(기존) | 지금 영업 여부의 기준 |
| `nextCloseTime`, `nextOpenTime` | 다음 종료·시작 시각 |
| `periods` | 브레이크 타임, 24시간 영업, 마지막 종료 시각 판정. 오늘부터 7일이며 임시 영업시간이 반영돼 있다 |
| `timeZone.id` | 장소 현지 시간으로 바꾸는 기준(IANA ID) |

상세 조회는 이미 `rating`·`currentOpeningHours` 때문에 Enterprise 등급이고 `timeZone`은 그보다 낮은 Pro 등급이라, 과금 등급과 호출 수가 늘지 않는다. 근거: [Place Details (New)](https://developers.google.com/maps/documentation/places/web-service/place-details)

### 응답 형식

점심 영업 중이고 브레이크 타임 뒤 새벽 2시까지 하는 예:

```json
{
  "openingHours": {
    "status": "open",
    "timeZoneId": "Asia/Tokyo",
    "nextCloseAt": { "date": "2026-12-16", "time": "15:00", "dayOffset": 0 },
    "nextOpenAt": { "date": "2026-12-16", "time": "17:00", "dayOffset": 0 },
    "lastCloseAt": { "date": "2026-12-17", "time": "02:00", "dayOffset": 1 },
    "validForSeconds": 5400
  }
}
```

`openingHours` 안의 필드는 항상 있고, 모르는 값은 `null`이다.

| 필드 | 뜻 |
| --- | --- |
| `status` | 아래 표의 다섯 값 |
| `timeZoneId` | 계산에 쓴 장소 시간대. 없거나 잘못된 값이면 `null` |
| `nextCloseAt` | 지금 영업 구간이 끝나는 시각. 영업 중일 때만 있다 |
| `nextOpenAt` | 다음에 여는 시각. 영업 중이면 **브레이크 타임 뒤 다시 여는 시각**일 때만 있다 |
| `lastCloseAt` | 오늘 영업의 마지막 종료 시각. 브레이크 타임이 없으면 `nextCloseAt`과 같다. `closed`면 `null` |
| `validForSeconds` | 응답 시점부터 이 값을 그대로 써도 되는 시간(초). 다음 영업 상태 변화와 장소 현지 자정 중 빠른 때까지다. 계산할 수 없으면 `null` |

시각은 **장소 현지 시간**의 `date`(`yyyy-MM-dd`), `time`(`HH:mm`), `dayOffset`(응답할 때의 현지 날짜와의 차이, 0=오늘, 1=내일)이다. 앱은 기기 시간대로 바꾸지 않는다. 자정 종료는 다음 날 `00:00`이다.

| `status` | 조건 | 시각 |
| --- | --- | --- |
| `open` | 영업 중 | `nextCloseAt`, `lastCloseAt`, 브레이크가 있으면 `nextOpenAt` |
| `open_24_hours` | 24시간 영업 | 모두 `null` |
| `on_break` | 브레이크 타임 | `nextOpenAt`, `lastCloseAt` |
| `closed` | 영업 종료 또는 시작 전 | `nextOpenAt` |
| `unknown` | 영업 여부를 모름(`openNow` 없음) | 모두 `null` |

### 계산 규칙 (백엔드)

1. **영업 여부는 `openNow`만 따른다.** 없으면 `unknown`이다. `periods`로 추정하지 않는다.
2. `nextCloseTime`·`nextOpenTime`을 `timeZone.id`의 현지 시각으로 바꾼다. 이미 지난 시각은 쓰지 않는다.
3. `periods`의 시각은 `date`·`hour`·`minute`로 읽는다. 한 구간의 종료와 다음 구간의 시작이 정확히 같으면 이어진 영업으로 합친다. `nextCloseTime`이 합친 구간의 중간 경계(예: 매일 24시에 나뉜 구간의 자정)면 합친 구간의 끝을 종료 시각으로 쓴다. `truncated`인 끝점은 조회 범위에서 잘린 자리이므로 실제 시작·종료 시각으로 쓰지 않는다.
4. **자정 이후 영업**: 구간은 **시작한 날**의 영업으로 본다. 17:00~다음 날 02:00이면 01:00에도 `open`이고 종료는 그날 02:00(`dayOffset` 0)이다. 어제 시작해 잘린 구간은 오늘 구간과 묶어 브레이크 타임으로 보지 않는다.
5. **브레이크 타임**: 같은 현지 날짜에 시작하는 영업 구간이 둘 이상일 때 그 사이의 시간이다. 앞 구간이 끝났고 같은 날 시작하는 다음 구간이 남았으면 `on_break`다. 새벽 2시에 닫고 저녁에 다시 여는 곳은 `closed`다.
6. **24시간 영업**: `openNow`가 `true`이고, 종료가 없는 구간 하나(날짜가 없으면 0시 0분 시작일 때만)이거나 합친 구간이 조회 범위 7일을 빈틈없이 덮을 때만이다. 종료 시각이 없다는 이유만으로 24시간으로 보지 않는다.
7. `periods`가 `openNow`나 `nextCloseTime`·`nextOpenTime`과 맞지 않으면 `periods`에서 얻은 값(브레이크, 24시간, 마지막 종료)을 버리고 2번의 시각만 쓴다.

### 정보가 부족할 때

추측하지 않고 모르는 값만 `null`로 둔다. 조회 자체는 성공(200)이다.

| 부족한 값 | 결과 |
| --- | --- |
| `currentOpeningHours` 또는 `openNow` | `unknown` |
| 영업 중인데 `nextCloseTime` 없음(24시간 아님) | `open`, `nextCloseAt: null`, `lastCloseAt: null` |
| 영업 종료인데 `nextOpenTime` 없음(7일 안에 열지 않는 경우 포함) | `closed`, `nextOpenAt: null` |
| `periods` 없음·모순 | `openNow`와 다음 시각만 사용. 브레이크 타임을 판정하지 못하므로 `lastCloseAt: null` |
| `timeZone.id` 없음·잘못된 ID | `openNow`대로 `open`·`closed`, 시각과 `validForSeconds`는 모두 `null`. 서버·기기 시간대나 좌표로 대신하지 않는다 |

### 앱 표시 (지도 상세 카드, AI 답변 공통 기준)

| 상태 | 카드 문구 예 |
| --- | --- |
| `open`, 브레이크 없음 | `영업 중 · 22:00까지`, 다음 날이면 `영업 중 · 내일 02:00까지` |
| `open`, 브레이크 있음 | `영업 중 · 15:00까지` / `브레이크 타임 뒤 17:00에 다시 열고 내일 02:00까지` |
| `open`, `lastCloseAt`만 `null` | `영업 중 · 15:00까지`. 오늘 마지막 종료라고 말하지 않는다 |
| `open`, 종료 시각 모름 | `영업 중 · 종료 시각 확인 불가` |
| `open_24_hours` | `24시간 영업` |
| `on_break` | `브레이크 타임 · 17:00에 다시 열어요` / `오늘 영업은 22:00까지` |
| `closed`, 여는 시각 있음 | `영업 종료 · 내일 11:00에 열어요`. 오늘이면 `오늘 11:00`, 2일 이상이면 날짜를 쓴다 |
| `closed`, 여는 시각 모름 | `영업 종료 · 다시 여는 시각 확인 불가` |
| `unknown` | `영업시간 확인 불가` |

- 종료 시각이 오늘이 아니면 항상 날짜를 함께 말한다. 값이 `null`인 문장은 빼고, 마지막 종료 시각이 없으면 그 부분을 말하지 않는다.
- 카드는 지금처럼 "평점·영업 정보" 버튼을 눌렀을 때만 조회하고, 받아 둔 값은 다시 조회하지 않는다.
- 앱 캐시의 유효 시간은 지금의 30분과 `validForSeconds` 중 짧은 쪽이다. 지나면 기존 "오래된 정보" 표시와 새로 고침 버튼을 보이고, 자동으로 다시 조회하지 않는다.
- 응답에 `openingHours`가 없거나 `null`이면(예전 서버) 지금처럼 `openNow`만 표시한다. 모르는 `status`는 `unknown`으로 본다. 적용 순서는 서버 먼저, 앱 나중이다.

### 코드 위치

| 책임 | 파일 |
| --- | --- |
| Google 구간 읽기·합치기 | `place/client/BusinessPeriods` |
| 상태·시각·유효 시간 계산(`Clock` 주입) | `place/client/OpeningHoursCalculator` |
| 응답 형식 | `place/dto/OpeningHoursResponse` |
| 앱 모델 / 문구 / 캐시 유효 시간 | 앱 `lib/models/map/place_opening_hours.dart` / `lib/utils/map/opening_hours_labels.dart` / `lib/providers/map/place_details_cache.dart` |

### 제한

- **미검증**: Google 문서는 `regularOpeningHours`의 24시간 표기(종료 없는 구간)만 설명하고, `currentOpeningHours`의 24시간 표기와 그때의 `nextCloseTime` 유무는 설명하지 않는다. 실제 응답 확인은 유료 호출이라 사용자 승인 뒤에 한다. 확인 결과 6번 규칙으로 구분할 수 없으면 종료 시각 확인 불가로 안내한다.
- 임시 휴업과 폐업은 구분하지 않는다(`businessStatus`를 요청하지 않음).
