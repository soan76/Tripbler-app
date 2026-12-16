# 실행 지시

[← AI 집사 API (1단계)](../assistant-api.md)

## 5. 실행 지시 (`actions`)

1단계 응답의 지시는 최대 1개다.

| `type` | `data` | 앱 동작 |
| --- | --- | --- |
| `map.showPlaces` | `resultSetId`, `places`(`PlaceResponse` 1~20개, [places-api.md](../places-api.md)), `radiusMeters`, `walkingMinutes` | 지도 탭으로 이동해 받은 목록을 표시한다. 다시 검색하지 않는다 |
| `map.showPlaceDetail` | `place`(`PlaceResponse`, 영업시간 포함) | 상세 카드 상태와 기존 상세 캐시에 반영하고 다시 조회하지 않는다. 탭은 옮기지 않는다(보조 지시) |
| `exchange.calculate` | 아래 | 받은 환율로 금액을 계산해 표시한다 |
| `tab.open` | `tab`: `exchange`, `map`, `translation`, `schedule`, `duty_free` | 하단 탭으로 이동 |
| `screen.open` | `screen`: `photo_translation`, `voice_translation` | 번역 탭의 해당 화면을 연다 |

- 탭은 번호가 아니라 이름으로 보낸다. 앱이 `TabNotifier`의 인덱스로 바꾼다. 나침반 요청은 `tab.open`의 `map`이다.
- 카메라 번역과 사진 번역 요청은 모두 `photo_translation`이다(촬영과 사진 선택이 한 화면에 있다).
- `radiusMeters`는 사용자가 거리를 말했을 때만 있다. "걸어서 10분"이면 `walkingMinutes`도 있고(분당 80m) 추정임을 안내한다. 서버가 실제 직선거리로 반경 밖 결과를 이미 뺐다.

`exchange.calculate`의 `data`:

```json
{
  "amount": 30000, "fromCurrency": "JPY", "toCurrency": "KRW", "rate": 9.12,
  "rateDate": "2026-12-16", "fetchedAt": "2026-12-16T10:20:00", "stale": false, "source": "FRANKFURTER"
}
```

- 금액 = `amount` × `rate`. 앱은 `ExchangeCalculator.convertFromBase`로 계산하고 환율 화면과 같은 형식으로 표시한다. 서버는 계산한 금액을 보내지 않는다.
- `amount`는 0보다 크고 1조 이하다.
- `rateDate`, `fetchedAt`, `stale`, `source`는 `ExchangeRateResponse`의 값을 그대로 옮긴다. `fetchedAt`에는 시간대 표시가 없으며 기존 환율 API와 같은 방식으로 읽는다.

### 앱의 실행 규칙
- 실행 전에 다시 검증한다(탭 이름, 유한한 양수 금액·환율, 아는 `type`). 통과하지 못하면 실행하지 않고 `rejected`로 기록한다.
- 만료는 **요청을 보낸 때부터** 앱의 경과 시간으로 센다. `expiresInSeconds`가 지났으면 실행하지 않고 `expired`로 기록한다.
- 같은 `actionId`는 한 번만 실행한다.
- 응답을 기다리는 동안 사용자가 탭을 옮겼으면 화면 이동 지시를 바로 실행하지 않고 "결과 보기" 버튼을 보여 준다. 누르면 만료와 상관없이 실행한다.
- `actionsVersion`이 앱이 아는 값보다 크거나 `type`을 모르면 `rejected`로 기록하고 "이 버전에서는 할 수 없어요"를 보여 준다. 서버는 요청의 `actionsVersion`보다 높은 버전의 지시를 보내지 않는다.

### `lastActionResults`

| 필드 | 값 |
| --- | --- |
| `actionId` | 지난 응답의 값 |
| `status` | `succeeded`, `failed`, `cancelled`, `expired`, `rejected` |
| `errorCode` | 앱이 정한 코드(`^[A-Z_]{1,50}$`) 또는 `null`. 로그에만 쓴다 |

이 대화에서 발급하지 않은 `actionId`는 오류 없이 무시한다. 이미 끝난 상태는 바꾸지 않는다.
