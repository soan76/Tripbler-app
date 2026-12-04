# 면세 규칙 앱 연결 전 모델·저장 호환 설계

작성: 2026-12-04 · 상태: 결정 반영, 앱 구현 완료 2026-12-04(11절이 앞 절보다 우선) · 서버 계약: `backend/docs/duty-free-rules-api.md` · 화면 설계: `docs/mockups/duty-free.md`

## 1. 범위

- 포함: 서버 면세 규칙(`GET /api/v1/duty-free/rules`)과 환율을 나눈 앱 모델, 담배 종류·단위, 출생 연도 기준 나이, 품목별 간이세율, 저장 형식과 기존 기록 이전, 계산 변경.
- 제외: 농축수산물·미신고 가산세 계산(응답에 있어도 앱은 읽지 않는다), 주류·담배 초과분 세액(서버도 주지 않음), 입국 국가 선택.
- 유지: 일정 귀국일 연동(`DutyFreeNotifier._syncReturn`, `ScheduleReturn`, `DutyFreeTravel.returnDate`·`returnFromSchedule`)은 바꾸지 않는다. 관련 테스트(`test/screens/duty_free_travel_test.dart`, `test/providers/duty_free_provider_test.dart`의 귀국일 부분)는 고치지 않고 그대로 통과해야 한다.

## 2. 지금 구조와 맞지 않는 곳

| 지금 앱 | 서버 규칙 | 영향 |
| --- | --- | --- |
| `DutyFreeRules`에 환율(`krwPerUsd`, `usdPerUnit`) | 환율 없음 | 규칙·환율 분리 |
| `liquorBottles` 2로 판정 | `maxBottles: null`(병 수 기준 없음) | 작은 병 3개가 "초과"로 잘못 나옴 |
| 담배 `tobaccoPacks` 10, 물건은 "갑 수"만 | 종류별 수량·단위(개비·mL·g), 한 종류만 면세 | 물건에 종류·단위량 필요 |
| `adult` 예/아니요(만 19세) | 출생 연도 기준(입국한 해 − 출생 연도 ≥ 19) | 질문·저장값 변경 |
| `taxRate` 하나(20%) | 일반 15% + 품목별 세율, 일반 세율 제외 품목 | 일반 물품에 세율 품목 필요 |
| 감면 30% | 30%, 20만원 상한 | 계산 변경 |
| `isExample` | 출처·`rulesVersion`·`checkedDate` | 표시 변경 |

## 3. 모델 구조

### 3-1. 규칙과 환율 분리

```
DutyFreeRules        서버 응답을 그대로 옮긴 불변 모델 + 받은 시각·stale
DutyFreeRates        USD 기준 환율(통화별 1단위 = ? USD, 1 USD = ? KRW) + fetchedAt·stale
DutyFreeCalculator   summarize(items, rules, rates, age, entryYear)
```

- **`DutyFreeRules`**(`lib/models/duty_free/duty_free_rules.dart` 다시 씀)
  - `country`, `rulesVersion`, `checkedDate`, `sources`(id·제목·URL·판·확인일), `notes`
  - `basicAllowance`: `limitUsd`, `includesDomesticDutyFreePurchases`
  - `ageRestriction`: `minimumAge`, `basis`(지금은 `birthYear`만), `appliesTo`(`{liquor, tobacco}`)
  - `liquor`: `maxLiters`, `maxUsd`, `maxBottles`(null 허용), `wholeItemTaxedWhenExceeded`
  - `tobacco`: `singleTypeOnly`, `limits: Map<TobaccoType, TobaccoLimit(quantity, unit)>`, `wholeItemTaxedWhenExceeded`
  - `perfume`: `maxMl`, `wholeItemTaxedWhenExceeded`
  - `selfReport`: `rate`, `maxKrw`
  - `simplifiedTax`: `generalRate`, `excluded: Set<TaxCategory>`, `categoryRates: Map<TaxCategory, CategoryRate(rate, baseAmountKrw?, thresholdKrw?)>`
  - 앱 메타: `receivedAt`(마지막으로 받은 시각), `stale`
  - 읽지 않는 필드: `agriculturalProducts`, `undeclaredPenalty`(제외 범위). 서버가 필드를 더해도 무시한다.
  - 읽기 규칙: 필수 값이 빠지거나 형식이 틀리면 전체를 실패로 본다(일부만 맞는 규칙으로 계산하지 않음). 앱이 모르는 담배 종류·세율 품목·단위는 그 줄만 버린다. 이렇게 버린 종류를 물건이 쓰면 그 물건은 "판정 불가"가 된다.
- **`DutyFreeRates`**(새 `lib/models/duty_free/duty_free_rates.dart`)
  - `usdPerUnit: Map<String, double>`, `krwPerUsd`, `fetchedAt`(서버 값), `stale`
  - `toUsd`·`fromUsd`는 지금 `DutyFreeRules`에 있는 것을 옮긴다. 통화 환율이 없으면 null을 돌려주고, 지금처럼 "환율이 없어 빠짐" 수를 센다.

### 3-2. 환율 받는 곳

- 기존 환율 API(`ExchangeRateApiService.fetchLatestRatesResponse`)를 `base=USD`, `targets=JPY,TWD,THB,EUR,KRW`(`DutyFreeItem.currencies`에서 USD를 뺀 것)로 부른다. 응답은 1 USD = ? 단위이므로 `usdPerUnit = 1 / rate`, `krwPerUsd = rates['KRW']`로 바꾼다.
- 환율 화면의 `ExchangeNotifier`는 쓰지 않는다. 그 상태는 사용자가 고른 기준 통화와 보이는 통화 목록에 따라 바뀌기 때문이다. 대신 같은 API Service를 쓰는 `dutyFreeRatesProvider`를 따로 둔다. `docs/mockups/duty-free.md` 7절 "기존 환율 Notifier·캐시"와 다르므로 결정 1이 필요하다.
- 캐시는 전용 키 `dutyFree.rates.v1`(환율·`fetchedAt`)에 둔다. `LocalStorageService.saveCachedRates(baseCurrency: 'USD')`를 쓰면, 환율 화면에서 USD를 기준으로 고른 경우 같은 키를 덮어쓰기 때문이다.
- TWD는 앱 환율 화면의 통화 목록(`currency_model.dart`)에 없고, 서버 환율 제공자(Frankfurter·대체 출처)가 TWD를 주는지 확인하지 못했다. 주지 않으면 TWD 물건은 지금처럼 "환율이 없어 합계에서 빠짐"으로 표시된다(추정 환율을 쓰지 않음). 실제 서버 호출로 확인하는 것은 미검증으로 남긴다.

### 3-3. 규칙·환율 상태(stale-while-revalidate)

| 상태 | 화면 |
| --- | --- |
| 규칙·환율 둘 다 새 값 | 지금과 같음 |
| 받지 못했지만 저장된 값이 있음 | 저장값으로 계산하고 `stale` 띠에 각각의 시각을 표시. 규칙은 `receivedAt`, 환율은 `fetchedAt` |
| 규칙이 없음(저장값도 없음) | 지금의 "계산 불가 · 다시 시도". 목록은 현지 금액만 |
| 규칙은 있고 환율만 없음 | 별도 기준 중 수량·용량 판정(담배, 향수, 주류 용량)은 보이고, 금액 판정(일반 한도, 주류 $400)과 세금은 "환율이 없어 계산 못 함" |

- 규칙 캐시 키는 나라별 `dutyFree.rules.v1.<나라 코드>`(예: `dutyFree.rules.v1.KR`)다. 서버 응답 원문 JSON과 받은 시각을 함께 저장하고, 읽을 때 3-1의 규칙으로 다시 해석한다. 해석에 실패하면 캐시가 없는 것으로 본다.
- 이 요청에는 인증 헤더를 붙이지 않는다. `ExchangeRateApiService`처럼 일반 `http.Client`를 쓴다. 보안 점검에서 나온 "만료 토큰을 붙이면 공개 경로도 401"을 피하기 위해서다.

## 4. 입력 정보

### 4-1. 담배

- `TobaccoType` 열거형: `cigarette`(궐련), `cigar`(엽궐련), `heatedTobacco`(궐련형 전자담배), `nicotineLiquid`(니코틴 용액), `eCigaretteOther`(기타 유형 전자담배), `otherTobacco`(그 밖의 담배). 서버 코드값과 1:1로 맞춘다.
- 단위는 종류가 정한다(`STICK`·`MILLILITER`·`GRAM`). 화면에서 단위를 따로 고르지 않는다.
- 물건 칸은 주류·향수처럼 **개수 × 개당 양**이다. `quantity`는 갑·상자·병 수이고, `volume`은 갑당 개비·병당 mL·개당 g이다. 종류별 합계(`quantity × volume`)를 규칙의 `quantity`와 비교한다.
- 갑당 개비에 기본값(20)을 미리 넣을지는 결정 4다.

### 4-2. 나이(출생 연도 기준)

- 판정: `entryYear − birthYear ≥ minimumAge`이면 주류·담배 별도 기준을 적용한다.
- `entryYear`는 귀국일의 해이고, 귀국일이 없으면 오늘의 해다. 귀국일은 일정 연동 값을 그대로 읽기만 한다.
- 무엇을 저장할지는 결정 2다.
  - (A, 추천) 출생 연도 숫자 하나(`birthYear`, 기기에만 저장)
  - (B) 연도마다 "○○○○년 이전 출생" 예/아니요와 그 질문의 연도
- 나이를 모르면 주류·담배 줄은 "나이를 정하면 판정해요"로 보이고, 초과로 보지 않는다.

### 4-3. 품목별 세금

- `TaxCategory` 열거형. 일반 물품에만 쓴다.
  - 간이세율 품목: `general`(일반 15%), `luxuryWatchBag`, `jewelryPreciousMetal`, `furProduct`, `leatherTextileFootwear`, `deerAntler`, `gamingMachine`
  - 일반 세율 제외 품목: `highEndFur`, `highEndCarpet`, `highEndFurniture`, `passengerCar`, `huntingGun`
- 물건 칸에 "세율 품목"을 하나 고른다. 새로 넣는 물건의 기본값은 `general`이고, 사용자가 볼 수 있게 드러낸다.
- 제외 품목이 하나라도 초과 계산에 들어가면 세금은 "이 품목은 세율을 계산하지 않아요"로 표시하고 합계를 내지 않는다.
- 세액 = `categoryRates`의 산식이다. 기준액이 있으면 `baseAmountKrw + (과세가격 − thresholdKrw) × rate`, 없으면 `과세가격 × rate`이다. 감면액 = `min(세액 × selfReport.rate, selfReport.maxKrw)`이다.
- 일반 한도 $800를 넘었을 때 넘은 금액을 어느 품목에서 빼는지는 공식 자료로 확인하지 못했다. 결정 3에서 정한다.

### 4-4. 구매처

- `PurchasePlace`(현지 상점·출국 면세점·기내 면세)는 그대로 둔다. 서버의 `includesDomesticDutyFreePurchases`가 모두 `true`라 계산은 같다.
- 앞으로 `false`인 나라가 생기면 출국 면세점 구매를 빼는 분기만 더한다.
- 구매처 안내 문구의 "(예시 기준)"은 규칙 값에 따라 바꾼다.

## 5. 저장 형식과 이전

### 5-1. 원칙

- 키는 `dutyFree.trip.v1`을 그대로 쓰고, 최상위에 `"schema": 2`를 더한다. `schema`가 없으면 1로 읽는다.
- 더하는 필드만 있고 지우거나 뜻을 바꾸는 필드는 없다. 그래서 불러올 때 다시 쓰지 않는다. 다음에 바꾸는 일이 생겨 저장할 때 자연히 2로 쓰인다. 불러오기만으로 기록이 바뀌지 않으므로 이전에 실패해도 잃는 것이 없다.
- 알 수 없는 값은 **null(모름)**로 두고 화면에 "확인 필요"로 드러낸다. 다른 값에서 미루어 채우지 않는다.

### 5-2. 필드별 처리

| 저장값 | schema 1(지금) | schema 2 | 기존 값 이전 |
| --- | --- | --- | --- |
| 나이 | `adult: bool`(없으면 true) | `birthYear: int?`, `legacyAdult: bool?` | `adult`를 `legacyAdult`로 그대로 읽는다. `true`는 만 19세 이상이라 연 나이로도 자격이 있다(만 나이 ≥ 19이면 연 나이 차도 ≥ 19). `false`는 연 나이로 자격이 있을 수 있어 **모름**으로 보고 다시 묻는다. 단, `true`가 사용자가 고른 값이 아니라 기본값이었을 수 있다(결정 5) |
| 담배 물건 | `quantity`=갑 수, `volume`=0 | `tobaccoType`, `quantity`, `volume`=개당 양 | `tobaccoType`이 없으면 종류 **모름**. 갑 수는 그대로 두고 개비로 바꾸지 않는다. 그 물건은 "확인 필요 · 종류와 갑당 개비를 넣어 주세요"이고, 담배 판정은 "판정 불가" |
| 주류 물건 | `quantity`·`volume`(병당 L) | 같음 | 그대로. 병 수는 판정에 쓰지 않는다(`maxBottles`가 null일 때) |
| 일반 물건 | 세율 품목 없음 | `taxCategory?` | 없으면 **모름**. 일반 한도 합계에는 그대로 넣는다(금액 판정에는 세율 품목이 필요 없음). 세금 추정에서만 다룬다(결정 3) |
| 영수증으로 넣은 담배 | 같음 | `tobaccoType` 없음, `needsCheck` | 위와 같다 |
| 지난 여행 | `generalUsd`, `liquorBottles`, `tobaccoPacks`, `perfumeMl` | 같은 필드 유지 + `liquorLiters?`, `tobacco?`(종류별 양 목록), `rulesVersion?` | 옛 요약은 다시 계산할 물건이 없으므로 값을 그대로 보인다. `rulesVersion`이 없으면 "예시 기준·예시 환율로 계산한 요약"이라고 표시한다. 새 요약은 `tobaccoPacks` 대신 `tobacco`를 쓰고 `rulesVersion`과 환율 시각을 남긴다 |

### 5-3. 버리지 않기

- `DutyFreeItem.fromJson`은 지금 형식이 틀린 항목을 버린다. 새 필드는 형식이 틀려도 그 필드만 모름(null)으로 두고 물건은 남긴다. 예를 들어 `tobaccoType`이 모르는 값이면 null이다.
- 새 앱으로 저장한 기록을 옛 앱이 읽어도 더한 필드는 무시된다. 다만 담배 `volume`이 0보다 큰 값이 되므로, 옛 앱의 담배 갑 수 표시는 그대로다(앱 되돌리기는 지원 범위 밖).

## 6. 계산 변경(`DutyFreeCalculator`)

- `summarize(items, rules, rates?, age, entryYear)`
- 일반 한도: 일반 물건의 USD 합계를 `basicAllowance.limitUsd`와 비교한다. 환율이 없는 물건은 지금처럼 빼고 센다.
- 주류: 용량 합계 vs `maxLiters`, USD 합계 vs `maxUsd`이다. `maxBottles`가 있을 때만 병 수를 본다. 나이가 자격 없음이면 "면세 안 됨", 모름이면 "판정 불가"이다.
- 담배: 종류별 합계 vs 그 종류 한도이다.
  - `singleTypeOnly`이고 두 종류 이상이면 "한 종류만 면세" 상태를 더한다. 어느 종류를 면세로 볼지는 고르지 않고 "초과"로 알린다.
  - 종류·개당 양을 모르는 물건이 있으면 "판정 불가"이다.
- 향수: 지금과 같다(나이 기준 없음).
- 상태 열거형 `SeparateLimitStatus`에 `unknown`(판정 불가)을 더한다. 화면은 이것을 "초과"가 아니라 "확인 필요"로 보인다.
- 세금(일반 한도 초과일 때만): 4-3절과 같다. 별도 기준 초과분(`wholeItemTaxedWhenExceeded`)은 계속 "계산하지 않음"으로 안내하되, 문구를 "넘으면 물건 가격 전체에 세금이 붙어요"로 바꾼다.

## 7. 수정할 파일

| 파일 | 할 일 |
| --- | --- |
| `lib/core/config/api_config.dart` | `dutyFreeRules` 경로 |
| `lib/models/duty_free/duty_free_rules.dart` | 다시 씀(3-1) |
| `lib/models/duty_free/duty_free_rates.dart` | 새 파일 |
| `lib/models/duty_free/duty_free_item.dart` | `TobaccoType`, `TaxCategory`, 새 필드·JSON, `DutyFreeTrip` 나이 필드. 지금 224줄인데 열거형이 늘면 `duty_free_kinds.dart`로 분리를 검토 |
| `lib/models/duty_free/duty_free_travel.dart` | `PastDutyFreeTrip` 새 필드 |
| `lib/services/duty_free/duty_free_rules_service.dart` | API 호출·캐시·stale(예시 값 제거) |
| `lib/services/duty_free/duty_free_rates_service.dart` | 새 파일(환율 API USD 기준·캐시) |
| `lib/services/duty_free/duty_free_storage_service.dart` | `schema` 읽기·쓰기, 나이 이전 |
| `lib/domain/duty_free/duty_free_calculator.dart` | 6절. 세금은 `duty_free_tax.dart`로 분리 |
| `lib/providers/duty_free/duty_free_provider.dart` | 규칙·환율 provider, `setBirthYear`, `_summaryOf`. `_syncReturn`은 건드리지 않음 |
| `lib/widgets/duty_free/duty_free_item_sheet.dart`·`duty_free_item_fields.dart` | 담배 종류·개당 양, 세율 품목 칸. 시트가 429줄이라 담배·세율 칸은 `duty_free_item_fields.dart`나 새 조각 파일로 |
| `lib/widgets/duty_free/duty_free_travel_sheet.dart` | 나이 질문(결정 2) |
| `lib/widgets/duty_free/duty_free_summary_sections.dart` | 담배 줄, `unknown` 상태, 기준 정보 줄(출처·판), `isExample` 제거 |
| `lib/widgets/duty_free/duty_free_declare_notice.dart` | 세율·감면 상한·제외 품목 문구 |
| `lib/widgets/duty_free/duty_free_list_parts.dart` | 기준 줄 나이 문구, 확인 필요 표시, stale 띠(규칙·환율 시각) |
| `lib/utils/duty_free/duty_free_format.dart`, `duty_free_end_sheet.dart`, `lib/screens/duty_free_past_trips_screen.dart` | 지난 여행 요약 표시 |
| `lib/screens/duty_free_screen.dart` | 규칙·환율 상태 조합 |
| `lib/screens/receipt_review_screen.dart` | 담배 줄은 종류 모름·확인 필요로 넣기만. 445줄이라 고치면 같은 작업에서 분리 |
| `docs/mockups/duty-free.md` | 머리말 상태, 4절 통화, 7절 환율 출처, 나이·담배·세율 칸 |

일정 쪽 파일(`lib/domain/schedule/*`, `lib/providers/schedule/*`)은 고치지 않는다.

## 8. 구현 순서

1. 모델: 규칙·환율 모델과 JSON 해석, `TobaccoType`·`TaxCategory`, 물건·지난 여행 새 필드
2. 저장: `schema 2` 읽기·쓰기와 schema 1 이전
3. 계산: 계산기 바꾸기와 세금 분리
4. Service: 규칙 API·캐시, 환율 Service·캐시
5. Provider 연결: 기존 귀국일 테스트가 그대로 통과하는지 확인
6. 화면: 메인이 기능과 기본 화면 → `design-improver` → `code-inspector`
7. 문서: `duty-free.md`, 진행 기록

1~3은 화면 없이 단위 테스트로 끝낼 수 있다. 4부터 기존 예시 값이 사라진다.

## 9. 테스트

- **모델**: 서버 응답 예시(`backend/docs/duty-free-rules-api.md`의 JSON)를 해석한다.
  - 필수 값이 빠지면 실패한다.
  - 모르는 담배 종류·세율 품목·단위는 그 줄만 버린다.
  - `maxBottles: null`을 읽는다.
  - 농축수산물·가산세 필드가 있어도 무시한다.
- **저장 이전**: schema 1 고정 문자열 몇 개로 확인한다.
  - `adult: true`·`false`·없음
  - 갑 수만 있는 담배
  - 세율 품목 없는 일반 물건
  - 옛 지난 여행
  - 이 기록들이 버려지지 않고 모름 값으로 읽히는지, 불러오기만으로 저장이 일어나지 않는지, 다시 저장하면 `schema: 2`인지 본다.
- **계산**
  - 작은 병 3개(합계 1.5L)는 이내
  - 2.1L는 초과
  - 궐련 200개비 이내 / 201개비 초과
  - 궐련 + 궐련형은 "한 종류만"
  - 종류 모름은 판정 불가
  - 출생 연도: 입국한 해 − 19 경계, 귀국일이 다음 해일 때, 귀국일이 없을 때
  - 나이 모름이면 주류·담배 판정 불가
  - 세금: 일반 15%, 가방 기준액 산식, 감면 20만원 상한, 제외 품목이면 합계 없음
- **Service**
  - 규칙: 성공 → 캐시 저장. 실패 → 캐시와 `stale`. 캐시도 없으면 예외. 캐시 해석 실패는 캐시 없음.
  - 인증 헤더를 붙이지 않는지
  - 환율: USD 기준 응답 변환, TWD가 없을 때 그 통화만 환산 불가
- **Provider**
  - 규칙만 실패, 환율만 실패, 둘 다 실패
  - 다시 시도
  - 화면이 사라진 뒤 늦게 온 응답을 버리는지
  - 귀국일 연동 기존 테스트 그대로
- **위젯**
  - 담배 종류 칸, 세율 품목 칸, 나이 질문
  - "확인 필요"·"판정 불가" 표시
  - 지난 여행 옛 요약 표시
  - stale 띠
  - 작은 화면·긴 글자
- 기존 면세 테스트 중 예시 값(`DutyFreeRulesService.example`, 20%·2병·10갑)에 기대는 테스트는 새 고정값으로 바꾼다.

## 10. 결정(2026-12-04, 사용자 채택)

1. 환율: 면세 전용 USD 기준 조회를 따로 한다. 단 기존 `ExchangeRateApiService`와 `LocalStorageService`의 환율 캐시 구조(통화별 숫자 JSON + 갱신 시각)를 재사용한다.
2. 나이: 출생 연도 숫자 하나를 기기에 저장한다.
3. 세금 추정: 계산 근거가 명확할 때만 계산한다(11-3).
4. 담배 개당 양: 기본값 없이 빈칸, 반드시 입력.
5. 기존 `adult` 값: 이어받지 않고 다시 묻는다(출생 연도 입력 전까지 나이 모름). 저장값은 지우지 않고 `legacyAdult`로 보존만 한다.

## 11. 보완(2026-12-04, 앞 절보다 우선)

### 11-1. 환율 재사용과 TWD

- `ExchangeRateApiService.fetchLatestRatesResponse(base: USD, targets: JPY,TWD,THB,EUR,KRW)`를 그대로 부르고, 응답의 `stale`·`fetchedAt`을 유지한다.
- 캐시는 `LocalStorageService.saveCachedRates`·`loadCachedRates`·`saveLastUpdated`·`loadLastUpdated`에 선택 인자 `scope`를 더해 재사용한다. `scope: 'dutyFree'`이면 키는 `exchange_cached_rates_dutyFree_USD`, `exchange_last_updated_dutyFree_USD`이다. `scope`가 없으면 기존 키 그대로라 환율 화면 저장값과 동작은 바뀌지 않는다.
- 캐시를 쓰는 조건은 환율 화면과 같은 `exchangeRateCacheMaxAge`(3일)다. 그보다 오래된 저장값은 쓰지 않고 환율 없음으로 본다.
- TWD 확인(2026-12-04): 서버 기본 출처 Frankfurter의 통화 목록(`/v1/currencies`)에 TWD가 없다. `base=USD&symbols=JPY,TWD` 요청은 HTTP 200에 JPY만 돌려준다. 서버 `ExchangeService`는 빠진 통화를 오류로 보지 않으므로 응답에 TWD가 없다. 대체 출처(currency-api)는 Frankfurter가 일시 장애일 때만 쓰인다. 그래서 평소에는 TWD 물건이 "환율이 없어 계산 못 함"이 되며, 앱은 TWD 환율을 추정하지 않는다. 앱 환율 화면 통화 목록(`currency_model.dart`)에도 TWD가 없다.

### 11-2. 입국 연도

- 출생 연도는 있는데 귀국일이 없으면 현재 연도를 가정하지 않는다. 입국 연도는 여행 시작 연도 이상이므로, 다음과 같이 판정한다.
  - 여행 시작 연도로 자격이 있으면 이후 어느 해에 입국해도 자격이 있다. 자격 있음으로 본다(가정 없음).
  - 아니면 "귀국일을 정하면 주류·담배를 판정해요"로 판정 불가다. 화면의 기준 줄과 주류·담배 줄에 안내하고, `변경`에서 귀국일을 정하게 한다.
- 귀국일이 있으면 그 해를 입국 연도로 쓴다(일정에서 가져온 귀국일 포함, 일정 연동 코드는 읽기만).

### 11-3. 세금 계산 조건

일반 물품 한도를 넘었고 아래를 모두 만족할 때만 예상 세금을 계산하고, 하나라도 어긋나면 "계산 불가"와 그 이유를 보인다.

- 일반 물품이 모두 세율 품목을 갖고 있다(모름이 없다).
- 모두 **같은** 세율 품목이고, 그 품목이 일반 세율 제외 품목이 아니며, 기준가격 산식(`thresholdKrw`)이 없는 **단일 비율**이다. 이 경우 면세 공제를 어느 물건에서 빼든 세액이 같으므로 공제 방식이 결과에 영향을 주지 않는다. 기준가격 산식이 있는 품목(보석·고급 시계·가방)은 물건별 과세가격 배분 근거가 없어 계산하지 않는다.
- 일반 물품 모두 달러 환산이 되고 원화 환율(`KRW`)이 있다.
- 세액 = (합계 − 한도) × 원화 환율 × 세율, 감면 = min(세액 × 감면율, 감면 상한).

### 11-4. 담배 입력 문구

| 종류 | 수량 칸 | 개당 양 칸 | 단위 |
| --- | --- | --- | --- |
| 궐련 `CIGARETTE` | 갑 수 | 갑당 개비 | 개비 |
| 궐련형 전자담배 `HEATED_TOBACCO` | 갑 수 | 갑당 개비 | 개비 |
| 엽궐련 `CIGAR` | 상자 수 | 상자당 개비 | 개비 |
| 니코틴 용액 `NICOTINE_LIQUID` | 병 수 | 병당 mL | mL |
| 기타 유형 전자담배 `E_CIGARETTE_OTHER` | 개수 | 개당 g | g |
| 그 밖의 담배 `OTHER_TOBACCO` | 개수 | 개당 g | g |
| 앱이 모르는 종류 | 개수 | 개당 양(규칙의 단위) | 규칙의 단위 또는 "단위 모름" |

종류 목록은 규칙에 있는 종류에서 고른다. 규칙이 없으면 위의 앱이 아는 6가지를 보인다.

### 11-5. 식별 정보 보존

- 담배 종류·세율 품목·단위·나이 적용 품목은 열거형으로 바꾸지 않고 **서버 코드 문자열**로 저장·비교한다. 이름표만 앱이 아는 코드에서 찾는다.
- 규칙 해석에서 앱이 모르는 코드는 버리지 않고 코드와 함께 남긴다. 단위를 모르면 한도는 있지만 단위를 모르는 것으로 표시하고, 그 종류의 판정은 판정 불가다. `singleTypeOnly`의 "종류 수"에는 센다.
- 물건의 `tobaccoType`·`taxCategory`도 모르는 코드여도 그대로 읽고 다시 쓴다. 규칙에 없는 코드를 쓰는 물건은 판정 불가·계산 불가다.

### 11-6. 판정 불가 표시

- 상태는 `none`·`within`·`over`·`unknown` 넷이다. 계산은 "모르는 것을 모두 0으로 놓아도 넘는가"로 초과를 확정한다. 확정 초과는 다른 물건이 판정 불가여도 `over`다. 확정 초과가 아니고 모르는 것이 하나라도 있으면 `unknown`이다.
- 일반 물품 한도도 같다. 환산 못 한 물건이 있으면 "남은 한도"를 보이지 않고 "환율이 없는 물건이 있어 판정할 수 없어요"를 보인다.
- 신고 안내는 확정 초과가 있으면 지금처럼 보인다. 확정 초과가 없고 판정 불가가 있으면 "판정할 수 없는 항목이 있어요. 신고가 필요한지 확인해 주세요"를 보인다. 판정 불가가 있을 때 "신고 필요 없음"이나 "한도 이내"를 보이지 않는다.

### 11-7. 점검 후 보완(2026-12-04)

- 용량 모름: 개당 양이 0인 주류·향수(영수증에서 용량을 못 읽은 줄, 예전 기록)는 담배처럼 용량 기준을 판정 불가로 둔다. 병 수와 주류 금액(환율이 있으면)은 그대로 더하고, 아는 값만으로 넘거나 나이 미달이면 초과다. 물건 줄에 "확인 필요"를 붙인다.
- 지난 여행 요약: 판정이 아니라 기록이므로 규칙 없이 물건에서 직접 모은다(물건 수, 주류 병 수·L, 향수 mL, 담배 종류별 양, 종류·개당 양을 모르는 담배 수). 일반 물품 합계는 환율이 있고 모두 환산했을 때만 남긴다. 새 요약은 `summaryVersion: 2`를 남기고, `summaryVersion`과 `rulesVersion`이 모두 없을 때만 예전(예시 환율) 요약으로 본다. 합계가 없는 새 요약은 "일반 물품 합계 미계산"으로 보인다.
- `includesDomesticDutyFreePurchases`: 일반 한도·주류·담배·향수마다 읽고, 빠지거나 bool이 아니면 규칙 해석 실패다. `false`인 기준에 출국 면세점(`PurchasePlace.departureDutyFree`) 물건이 있으면 그 물건을 0으로 놓고 판정해, 넘으면 초과, 아니면 판정 불가다(빼고 "이내"로 판정하지 않는다). 일반 한도면 세금도 계산하지 않는다. 기내 면세는 국내 면세점으로 보지 않았다(근거 확인 전).
- 환율 SWR: 3일 안의 저장값이 있으면 먼저 `stale`로 보이고 새로 받으면 바꾼다. 새로 받지 못하면 저장값을 둔다. 저장값 없이 처음 받는 중에는 환율 없이 계산해 수량·용량 판정을 먼저 보이고, 일반 물품 한도는 "환율을 불러오는 중"으로 보인다.
