# 도구와 실행 책임

[← 3-5. 도구 실행 구조(서버 도구와 앱 실행)](../03-tool-execution.md)

## 기능별 실행 책임
서버 도구는 HTTP로 자기 API를 다시 부르지 않고, 기존 Service 빈을 직접 호출한다. 앱 실행은 기존 Notifier 메서드를 호출한다.
- **입력 검증은 컨트롤러와 같게 한다.** 일부 검증은 Service가 아니라 컨트롤러에 있다. 예: `PlaceController`의 검색어 앞뒤 공백 제거와 1~100자 확인, 위도·경도 범위와 짝 확인(`PlaceService.searchText`는 컨트롤러가 검증했다고 가정한다). 서버 도구는 해당 컨트롤러와 **같은 검증**을 거친 뒤 Service를 부른다. 검증 규칙은 컨트롤러와 도구가 함께 쓰도록 공용 위치로 옮기고, 기존 API의 동작과 오류 응답은 바꾸지 않는다.
- **인증, 사용자별 호출 제한, 캐시는 기존 그대로다.** 사용자 ID는 인증된 토큰에서만 정한다. 호출 제한(장소 검색·상세, 번역)과 캐시(환율·시세의 `*ResponseCache`)는 Service에 있으므로 그대로 적용된다. 집사 요청이라고 한도를 따로 늘리거나 우회하지 않는다.

| 의도 | 서버가 하는 일 | 앱이 하는 일 | 완료로 보는 때 |
|---|---|---|---|
| `place.search` | `PlaceService.searchText(userId, …)` (기존 사용자별 한도 적용) | 받은 결과를 지도에 표시. `MapNotifier`에 서버 결과를 그대로 표시하는 메서드를 추가하며, 다시 검색하지 않는다. | 앱이 표시 성공을 확인한 때 |
| `place.nearby` | 스냅숏의 위치와 장소 종류로 `PlaceService.searchText(userId, query, lat, lng)`. 외부 접근이 막힌 `/nearby`와 사용자별 한도가 없는 `PlaceService.searchNearby`는 쓰지 않는다(`/nearby` 차단은 그대로 둔다). 반경을 말했으면 아래 거리 검증을 한다. | 위와 같다. 위치가 없으면 서버가 되묻기([3-3](../01-natural-language-understanding.md)) | 위와 같다 |
| `place.detail` | `PlaceService.getPlaceDetails(userId, placeId)` 한 번. 영업시간(`openingHours`)도 이 결과에 들어 있다(아래 "장소 영업시간") | 받은 상세를 기존 상세 카드 상태에 반영. 기존 `PlaceDetailsCache`를 함께 쓰고 다시 조회하지 않는다. | 서버 조회 성공. 카드 표시는 지도 탭일 때만 |
| `exchange.rate` | `ExchangeService.getRates(base, targets)` (기존 `ExchangeResponseCache`) | 받은 값 표시 | 서버 조회 성공 |
| `exchange.convert` | 위와 같이 환율만 조회 | **기존 `ExchangeCalculator.convertFromBase`로 금액 계산**하고 환율 화면과 같은 형식으로 표시 | 앱 계산 성공 |
| `crypto.price` | `CryptoService.getCurrentPrice(coin, currency)` | 받은 값 표시 | 서버 조회 성공 |
| `translate.text` | `TranslationService.translate(userId, clientIp, …)` (기존 한도·모델 선택) | 번역문을 그대로 표시. 집사 LLM이 번역문을 고쳐 쓰지 않는다. | 서버 번역 성공 |
| `app.open` | 화면 이름 검증 | `TabNotifier.selectTab`, 사진 번역 화면 열기. 나침반은 따로 화면이 없어 지도 탭을 연다. | 앱이 화면 이동을 확인한 때 |
| `dutyfree.rules`(3단계) | `DutyFreeRulesService` | 받은 규칙 표시 | 서버 조회 성공 |
| `schedule.*`(3단계) | 매개변수 검증. 추가·수정은 확인 대기 작업 생성 | 조회는 `ScheduleNotifier` 상태에서 필요한 날짜만, 추가·수정은 확인 뒤 `ScheduleNotifier`로 저장 | 앱 조회·저장 성공 |
| `dutyfree.addItem`·`dutyfree.summary`(3단계) | 매개변수 정규화, 등록은 확인 대기 작업 생성 | 확인 뒤 `DutyFreeNotifier.add`, 합계는 `dutyFreeSummaryProvider` | 앱 등록·계산 성공 |
| `memory.*`(5단계) | 기억 저장·조회·삭제 Service([7-5](../05-long-term-memory-rag.md#7-5-5단계-구조화된-장기-기억과-개인화)) | 없음 | 서버 저장·삭제 성공 |

- 주변 검색의 반경: 텍스트 검색은 좌표를 위치 편향(locationBias, 지금 반경 5,000m 원)으로만 넘긴다. 편향은 결과를 그 안으로 **제한하지 않는다.** 그래서 사용자가 "500m 안", "걸어서 10분"처럼 반경을 말했으면, 서버가 각 결과 좌표와 기준 위치의 실제 거리를 계산해 반경 밖 결과를 뺀다. 걸러서 0건이면 빈 결과로 안내한다. 도보 시간은 추정 환산값으로 바꾼 거리라서 안내에 추정임을 밝힌다([3-3](../01-natural-language-understanding.md) 정규화). 반경을 말하지 않았으면 걸러 내지 않는다.
- 금액 계산을 앱에서 하는 이유: 환율 화면과 같은 공식, 같은 반올림, 같은 표시 형식을 쓰기 위해서다. 서버는 `base`=원래 통화, `targets`=[바꿀 통화]로 조회해 환율 하나를 넘기고, 앱은 그 환율로만 계산한다. 앱의 `ExchangeNotifier` 상태(사용자가 보던 금액, 통화 목록)는 바꾸지 않는다. 사용자가 "환율 화면에서 보여줘"라고 할 때만 기존 메서드로 바꾼다.
- 결과 데이터 상태를 그대로 넘긴다: 환율은 `ExchangeRateResponse`의 `rateDate`·`fetchedAt`·`stale`·`source`, 시세는 `CryptoPriceResponse`의 `fetchedAt`·`stale`. 앱은 환율 화면과 같은 방식으로 기준 시각, 오래된 값, 대체 출처를 표시한다. 기준 시각을 응답 받은 시각으로 바꾸지 않는다. 외부 제공자의 일시적 장애(시간 초과, 연결 실패, 429·5xx, `common/cache/ProviderFailures`)일 때만 캐시 값이 `stale: true`로 오는 서버 규칙도 그대로다.

### 장소 영업시간
2026-12-16 사용자 결정. 장소 상세 API와 지도 상세 카드에는 구현했고, 집사 연결은 구현 전이다. 형식과 계산 규칙은 [places-api.md](../../../backend/docs/places-api/opening-hours.md) "영업시간" 절을 따른다.
- 기존 Google Places 상세 조회에 `nextCloseTime`, `nextOpenTime`, `periods`, `timeZone.id`를 더해 받는다. 영업시간을 찾으려고 인터넷을 검색하거나 API를 더 부르지 않는다.
- 종료·재개 시각, 브레이크 타임, 24시간 영업, 자정 이후 영업은 **백엔드가 장소 현지 시간으로 계산**한다. LLM과 앱은 시각을 계산하지 않는다.
- 정보가 부족하면 추측하지 않고 모르는 부분만 확인할 수 없다고 안내한다.
- 지도 상세 카드도 같은 값을 보여 준다. 요일별 전체 영업시간표 화면은 추후 구현한다.

## 허용된 도구와 매개변수 검증
- **서버**: 의도 → 도구 대응표(허용 목록)에 없는 도구는 부르지 않는다. 매개변수 검증은 [3-3](../01-natural-language-understanding.md)을 따른다. 결과 개수와 문자열 길이에 상한을 둔다.
- **앱도 한 번 더 확인한다**: 서버 지시라도 기존 검증 규칙을 다시 적용한다. 탭 번호는 `TabState.isValidTabIndex`, 검색어는 `SearchQueryNormalizer`, 환율은 `ExchangeCalculator.isValidRate`, 금액은 유한한 양수인지 본다. 통과하지 못하면 실행하지 않고 `rejected`로 처리한다.

## 실행 전 권한과 사용자 확인
| 확인 | 처리 |
|---|---|
| 로그인 | 엔드포인트가 인증을 요구한다([3-1](../../ai-assistant-roadmap.md#3-1-구성)). 장소·번역 Service의 사용자별 한도도 그대로 적용된다. |
| 기기 권한(위치, 카메라, 마이크) | 앱이 실행 전에 확인한다. 권한이 없으면 AI 지시만으로 시스템 권한 창을 띄우지 않는다. 말풍선에 "위치 권한 허용" 버튼을 보여 주고, 사용자가 누르면 기존 권한 흐름(`permission_handler`)을 탄다. |
| 사용자 데이터를 바꾸는 실행 | 일정 저장, 면세 기록 변경, 환율 화면 통화 목록 변경은 `requiresConfirmation: true`다. [3-4](../02-short-term-memory.md)의 `confirm` 대기 작업으로 확인받은 뒤에만 실행한다. |
| 작성 중인 화면을 떠나는 이동 | 일정 입력처럼 저장하지 않은 내용이 있으면(`ScheduleDraftNotifier`) 이동 전에 묻는다. |
| 조회만 하는 실행 | 바로 실행한다. |
