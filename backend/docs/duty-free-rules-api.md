# 면세 규칙 API

입국할 때 여행자 휴대품의 면세 한도, 술·담배·향수 별도 기준, 자진신고 감면, 간이세율을 준다. 앱의 면세 화면(저장소 루트 `docs/mockups/duty-free.md`)이 계산에 쓴다.

- 값은 서버 리소스 `src/main/resources/duty-free/rules-kr.json`에 있다. 코드에는 값을 두지 않는다. 파일 목록은 `application.properties`의 `duty-free.rules.locations`(쉼표로 나열)다.
- 서버가 뜰 때 파일을 한 번 읽고 검사한다(`DutyFreeRulesValidator`). 값이 빠졌거나 범위를 벗어났거나 알 수 없는 코드 값이거나 없는 출처를 가리키거나 판 정보(`rulesVersion`·`checkedDate`)가 출처 확인일과 맞지 않으면 **서버를 띄우지 않는다**. 틀린 기준을 내보내지 않기 위해서다.
- 파일은 주입된 `ObjectMapper`(Boot 설정은 알 수 없는 필드를 무시한다)와 상관없이 **엄격하게** 읽는다: 알 수 없는(오타) 필드, 빠진 키, `boolean`·`int` 필드의 `null`, JSON 뒤 남은 내용이 있으면 실패한다. 값이 없는 필드(예: `maxBottles`, `baseAmountKrw`)도 키를 빼지 말고 `null`로 적는다.
- 응답 객체는 서버 메모리에 하나만 두고 모든 요청이 함께 쓰므로, 안의 목록은 읽기 전용이다.
- 외부 API를 호출하지 않는다. 관세청 공식 API는 확인하지 못했고, 법령 원문을 사람이 확인해 파일에 옮긴다(2절, 6절).
- **환율은 주지 않는다.** 달러 환산은 기존 환율 API(`GET /api/v1/exchange/rates`)를 따로 쓴다.
- 지금은 한국(`KR`) 입국 규칙만 있다.

## 1. 요청

`GET /api/v1/duty-free/rules?country=KR` (로그인 필요 없음)

| 파라미터 | 필수 | 규칙 |
| --- | --- | --- |
| `country` | 아니요(기본 `KR`) | 입국 나라, ISO 3166-1 영문 2자리. 대소문자 무관. 빈 값(`country=`)은 Spring 규칙대로 기본값 `KR`로 처리한다 |

- `SecurityConfig`에 `GET /api/v1/duty-free/rules`를 `permitAll`로 적었다(다른 메서드는 마지막 `anyRequest().permitAll()`로 열려 있고 MVC가 405로 답한다). 공개 법령 기준이고 서버 메모리 값만 돌려주므로(외부 호출·DB 없음) 로그인과 호출 제한을 두지 않았다.

## 2. 응답

`200` (값은 2026-12-04 확인 기준, 일부 줄임)

```json
{
  "country": "KR",
  "countryName": "대한민국",
  "rulesVersion": "KR-2026-12-04",
  "checkedDate": "2026-12-04",
  "currency": "USD",
  "basicAllowance": { "limitUsd": 800, "includesDomesticDutyFreePurchases": true, "sourceIds": ["customs-rule-48"] },
  "agriculturalProducts": { "maxKgPerItem": 5, "maxTotalKg": 40, "maxTotalPriceKrw": 100000, "countsTowardBasicAllowance": true, "sourceIds": ["kcs-traveler-guide"] },
  "ageRestriction": { "minimumAge": 19, "ageBasis": "BIRTH_YEAR", "appliesTo": ["LIQUOR", "TOBACCO"], "sourceIds": ["customs-rule-48"] },
  "liquor": { "maxTotalLiters": 2, "maxTotalUsd": 400, "maxBottles": null, "includesDomesticDutyFreePurchases": true, "wholeItemTaxedWhenExceeded": true, "sourceIds": ["customs-rule-48"] },
  "tobacco": {
    "singleTypeOnly": true, "includesDomesticDutyFreePurchases": true, "wholeItemTaxedWhenExceeded": true,
    "types": [
      { "type": "CIGARETTE", "quantity": 200, "unit": "STICK" },
      { "type": "CIGAR", "quantity": 50, "unit": "STICK" },
      { "type": "HEATED_TOBACCO", "quantity": 200, "unit": "STICK" },
      { "type": "NICOTINE_LIQUID", "quantity": 20, "unit": "MILLILITER" },
      { "type": "E_CIGARETTE_OTHER", "quantity": 110, "unit": "GRAM" },
      { "type": "OTHER_TOBACCO", "quantity": 250, "unit": "GRAM" }
    ],
    "sourceIds": ["customs-rule-48"]
  },
  "perfume": { "maxMilliliters": 100, "includesDomesticDutyFreePurchases": true, "wholeItemTaxedWhenExceeded": true, "sourceIds": ["customs-rule-48"] },
  "selfReport": { "reductionRate": 0.30, "maxReductionKrw": 200000, "sourceIds": ["customs-act-96"] },
  "undeclaredPenalty": { "rate": 0.40, "repeatRate": 0.60, "sourceIds": ["kcs-traveler-guide"] },
  "simplifiedTaxRates": {
    "generalRate": 0.15,
    "generalRateExcludedCategories": ["LIQUOR", "TOBACCO", "HIGH_END_FUR", "HIGH_END_CARPET", "HIGH_END_FURNITURE", "PASSENGER_CAR", "HUNTING_GUN"],
    "categoryRates": [
      { "category": "GAMING_MACHINE", "rate": 0.47, "baseAmountKrw": null, "thresholdKrw": null },
      { "category": "JEWELRY_PRECIOUS_METAL", "rate": 0.45, "baseAmountKrw": 721200, "thresholdKrw": 4808000 },
      { "category": "LUXURY_WATCH_BAG", "rate": 0.45, "baseAmountKrw": 288450, "thresholdKrw": 1923000 },
      { "category": "FUR_PRODUCT", "rate": 0.19, "baseAmountKrw": null, "thresholdKrw": null },
      { "category": "LEATHER_TEXTILE_FOOTWEAR", "rate": 0.18, "baseAmountKrw": null, "thresholdKrw": null },
      { "category": "DEER_ANTLER", "rate": 0.21, "baseAmountKrw": null, "thresholdKrw": null }
    ],
    "sourceIds": ["customs-decree-96", "customs-act-81"]
  },
  "sources": [
    { "id": "customs-rule-48", "title": "관세법 시행규칙 제48조 …", "url": "https://www.law.go.kr/법령/관세법시행규칙/제48조",
      "version": "[시행 2026. 7. 31.] [재정경제부령 제42호, 2026. 7. 31., 일부개정]", "checkedDate": "2026-12-04" }
  ],
  "notes": ["면세 여부와 세액은 세관 심사로 정해진다. 이 값은 계산 참고용이다.", "…"]
}
```

### 필드

| 필드 | 뜻 |
| --- | --- |
| `rulesVersion` | 규칙 파일 판. 값을 바꾸면 함께 바꾼다. 앱 캐시가 바뀐 규칙을 알아보는 데 쓴다 |
| `checkedDate` | 출처를 마지막으로 확인한 날 |
| `currency` | 달러 한도의 통화. 늘 `USD` |
| `basicAllowance.limitUsd` | 기본면세범위. 각 물품 과세가격 합계 기준 |
| `basicAllowance.includesDomesticDutyFreePurchases` | `true`: 국내 면세점에서 산 물건의 구매가격도 한도에서 뺀다 |
| `agriculturalProducts` | 농림축수산물: 품목당 kg, 총 kg, 해외 취득가격 합계(원). 기본면세범위 안에서 따로 적용 |
| `ageRestriction` | `ageBasis=BIRTH_YEAR`: (입국한 해 − 출생 연도) < `minimumAge`이면 `appliesTo` 품목의 별도면세범위가 없다. 법 문구는 "19세 미만인 사람(19세가 되는 해의 1월 1일을 맞이한 사람은 제외)". `appliesTo` 값은 `LIQUOR`·`TOBACCO`만 쓸 수 있다(향수는 대상이 아니다) |
| `liquor` | 용량 합계 `maxTotalLiters` 이하이고 가격 합계 `maxTotalUsd` 이하여야 면세. `maxBottles=null`은 병 수 제한이 없다는 뜻 |
| `tobacco.types` | 종류별 면세 수량. `unit`: `STICK`(개비), `MILLILITER`, `GRAM`. `HEATED_TOBACCO`·`NICOTINE_LIQUID`·`E_CIGARETTE_OTHER`는 법령 표의 전자담배(궐련형·니코틴용액·기타유형) |
| `tobacco.singleTypeOnly` | `true`: 두 종류 이상을 가져오면 한 종류만 면세 |
| `*.includesDomesticDutyFreePurchases` (술·담배·향수) | 국내 면세점에서 산 수량도 별도면세범위에서 뺀다 |
| `*.wholeItemTaxedWhenExceeded` | `true`: 별도면세범위를 넘으면 넘은 부분이 아니라 **그 물품 가격 전체**가 과세가격이다 |
| `selfReport` | 자진신고하면 관세(간이세율 물품은 간이세율 세액)의 `reductionRate`만큼, `maxReductionKrw`원까지 줄인다 |
| `undeclaredPenalty` | 미신고 적발 가산세(납부할 세액 대비). `repeatRate`는 2년 안에 2회 이상 |
| `simplifiedTaxRates.generalRate` | 간이세율 별표 2 제4호(다른 호에 해당하지 않는 물품) |
| `simplifiedTaxRates.generalRateExcludedCategories` | 제4호 단서로 일반 세율에서 빠지는 물품(고급모피·고급융단·고급가구·승용자동차·수렵용 총포류·주류·담배). 이 응답으로는 세액을 계산할 수 없다 |
| `simplifiedTaxRates.categoryRates` | 별표 2 제1호·제3호. `baseAmountKrw`·`thresholdKrw`가 있으면 과세가격이 `thresholdKrw`를 넘을 때 세액 = `baseAmountKrw` + (과세가격 − `thresholdKrw`) × `rate` |
| `sources`, `*.sourceIds` | 값마다 출처를 가리킨다. 모든 `sourceIds`는 `sources[].id`에 있다(서버 시작 때 검사) |
| `notes` | 계산 한계와 넣지 않은 값 |

- 금액·비율은 JSON 숫자(서버는 `BigDecimal`)다. 비율은 0~1 소수다(0.30 = 30%).
- 코드 값은 아래 목록만 쓸 수 있다(서버 시작 때 검사). 새 값은 앱이 알아보도록 앱과 함께 `DutyFreeRulesValidator` 목록을 늘린다.
  - `tobacco.types[].type`: `CIGARETTE`, `CIGAR`, `HEATED_TOBACCO`, `NICOTINE_LIQUID`, `E_CIGARETTE_OTHER`, `OTHER_TOBACCO` (나라 안에서 중복 불가)
  - `tobacco.types[].unit`: `STICK`, `MILLILITER`, `GRAM`
  - `simplifiedTaxRates.categoryRates[].category`: `GAMING_MACHINE`, `JEWELRY_PRECIOUS_METAL`, `LUXURY_WATCH_BAG`, `FUR_PRODUCT`, `LEATHER_TEXTILE_FOOTWEAR`, `DEER_ANTLER` (중복 불가, 목록은 비울 수 없다)
  - `simplifiedTaxRates.generalRateExcludedCategories[]`: `LIQUOR`, `TOBACCO`, `HIGH_END_FUR`, `HIGH_END_CARPET`, `HIGH_END_FURNITURE`, `PASSENGER_CAR`, `HUNTING_GUN`
- 목록 원소에 `null`이나 빈 문자열을 넣을 수 없다(`notes` 포함).
- `checkedDate`는 `sources[].checkedDate` 중 가장 늦은 날과 같고, `rulesVersion`은 `<country>-<checkedDate>`(예: `KR-2026-12-04`)여야 한다. 미래 날짜는 검사하지 않는다(서버 시계에 기대지 않기 위해).

## 3. 오류

모든 오류는 공통 `ErrorResponse`(`timestamp`, `status`, `code`, `message`, `path`) 형식이다.

| 상황 | 상태 | code |
| --- | --- | --- |
| `country`가 영문 2자리가 아님 | 400 | `INVALID_REQUEST` |
| 규칙이 없는 나라(지금은 `KR` 말고 전부) | 404 | `DUTY_FREE_COUNTRY_NOT_SUPPORTED` |
| GET 외의 메서드 | 405 | `METHOD_NOT_ALLOWED` |

## 4. 값별 출처 (2026-12-04 확인)

법령은 국가법령정보센터 현행 본문을 브라우저로 열어 확인했다.

| 값 | 출처 | 조항 |
| --- | --- | --- |
| 기본면세범위 미화 800달러, 국내 면세점 구매가격 공제 | 관세법 시행규칙 [시행 2026. 7. 31.] [재정경제부령 제42호] https://www.law.go.kr/법령/관세법시행규칙/제48조 | 제48조 제2항 |
| 술 2L 이하·미화 400달러 이하(병 수 기준 없음) | 같은 규칙 | 제48조 제3항 표 |
| 담배 궐련 200개비, 엽궐련 50개비, 전자담배 궐련형 200개비·니코틴용액 20mL·기타유형 110g, 그 밖의 담배 250g, 둘 이상 종류는 한 종류로 한정 | 같은 규칙 | 제48조 제3항 표 |
| 향수 100mL | 같은 규칙 | 제48조 제3항 표 |
| 19세 미만(19세가 되는 해 1월 1일을 맞은 사람 제외) 술·담배 면제 없음, 국내 면세점 구매 수량 공제, 초과 시 물품 가격 전체가 과세가격 | 같은 규칙 | 제48조 제3항 본문 |
| 자진신고 감면 관세의 100분의 30, 20만원 한도 | 관세법 [시행 2026. 10. 2.] [법률 제21490호] https://www.law.go.kr/법령/관세법/제96조 | 제96조 제2항 |
| 간이세율 적용 근거 | 같은 법 https://www.law.go.kr/법령/관세법/제81조 | 제81조 |
| 간이세율: 제4호 일반 15%, 제1호 투전기 등 47%, 보석·귀금속 721,200원 + 4,808,000원 초과액의 45%, 고급 시계·가방 288,450원 + 1,923,000원 초과액의 45%, 제3호 모피 19%, 가죽·방직용 섬유 제품·신발류 18%, 녹용 21%, 제4호 단서 제외 물품 | 관세법 시행령 [시행 2026. 7. 1.] [대통령령 제36140호] [별표 2](개정 2023. 2. 28.) https://www.law.go.kr/법령/관세법시행령/제96조 | 제96조 제1항, 별표 2 |
| 간이세율을 적용하지 않는 물품(상업용 수량, 관세청장이 정하는 고가품 등) | 같은 시행령 | 제96조 제2항 (`notes`에만 적음) |
| 농축수산물 품목당 5kg·총량 40kg·해외취득가격 10만원 이내 | 관세청 여행자 휴대품 통관 안내 https://www.customs.go.kr/kcs/cm/cntnts/cntntsView.do?cntntsId=829&mi=2842 (페이지에 기준일 없음) | 면세범위 문단 |
| 미신고 가산세 납부세액의 40%, 2년 안에 2회 이상 60% | 같은 관세청 안내 | 자진신고 문단 |

관세청 안내 페이지도 기본 800달러, 술 2L·400달러, 필터담배 200개비, 니코틴용액 20mL, 향수 100mL, 19세 미만 술·담배 제외, 자진신고 30% 경감을 같은 값으로 적고 있다.

### 확인하지 못했거나 넣지 않은 값

- **자진신고 감면 상한**: 관세청 안내 페이지에는 상한 금액이 없다. 법 제96조 제2항의 20만원을 쓴다.
- **농축수산물 기준과 가산세율**: 관세청 안내 페이지로만 확인했다. 근거 고시(여행자 휴대품 통관 고시)와 가산세 법 조항 원문은 읽지 않았다.
- **보석·고급 시계·가방의 `thresholdKrw` 이하 금액**: 별표 제1호는 개별소비세가 과세되는 물품에만 적용된다. `baseAmountKrw`는 `thresholdKrw` × 15%와 같아 그 이하에 제4호(15%)를 적용한다고 읽히지만, 별표 문구로 직접 확인한 것은 아니다.
- **법 제81조 제4항의 단일 간이세율과 그 적용 금액**: 확인하지 못해 넣지 않았다.
- **주류·담배 초과분 세액**: 간이세율에서 빠지고 관세·주세·개별소비세 등 정식 세율로 매긴다. 서버가 주지 않는다.
- **앞으로 시행될 개정**: 관세법 시행규칙 검색 목록에 시행 예정 개정(재정경제부령 제12호 관련 2027. 1. 1. 시행분)이 보였으나, 그것이 제48조를 바꾸는지 확인하지 못했다. 재정경제부령 제12호(2026. 3. 20.)의 시행 2026. 4. 1. 판 제48조는 현행과 같다.

### 앱 예시 값과 다른 점

| 항목 | 앱 예시 | 공식 기준 |
| --- | --- | --- |
| 술 | 2병·2L·$400 | 병 수 기준 없음, 2L·$400 |
| 담배 | 10갑 | 종류별 수량(궐련 200개비 = 10갑에 해당) + 한 종류만 |
| 일반 물품 세율 | 20% | 간이세율 15%(제4호), 품목별 다른 세율 있음 |
| 자진신고 감면 | 30% | 30%, 20만원 한도 |

## 5. 테스트

- `DutyFreeRulesServiceTest`: 실제 규칙 파일 값(위 4절, 품목별 간이세율·농축수산물·가산세 포함), 모든 `sourceIds`가 `sources`에 있음, 응답 목록 읽기 전용, 대소문자, 없는 나라, 잘못된 파일(없는 출처, 0 이하 한도, 1 넘는 비율, `null` 항목, 빠진 키, 같은 나라 중복, 읽을 수 없는 파일)이면 시작 실패.
- `DutyFreeRulesFileValidationTest`: 검사 분기마다 NPE가 아니라 "면세 규칙 파일이 잘못되었습니다(위치): …"로 실패하는지. `null` `ageBasis`·`unit`, 알 수 없는 `unit`·`type`·`category`·제외 품목, `appliesTo`의 `null`·`PERFUME`, 담배 `type`·`category`·`sources` id 중복, 빈 `categoryRates`, https 아닌 URL, `baseAmountKrw`/`thresholdKrw` 한쪽만, 목록 `null`·빈 원소, `maxBottles` 0, `country` 형식, `currency` USD 아님, `checkedDate`·`rulesVersion` 불일치, 오타·빠진·`null` 원시 필드, 빈 파일 목록("파일이 없습니다").
- `DutyFreeRulesBootMapperTest`: Boot 자동 설정 `ObjectMapper`(알 수 없는 필드 무시)로도 한국 파일을 읽고, 오타·알 수 없는 필드와 빠진·`null` `boolean`/`int`는 실패하는지.
- `DutyFreeRulesControllerTest`: 실제 규칙 파일·실제 `SecurityConfig`로 로그인 없이 200과 응답 필드, 소문자 나라 코드, 404, 400(`INVALID_REQUEST`, 3자리·숫자 포함), 빈 `country=`는 기본값 `KR`, 405(`METHOD_NOT_ALLOWED`), 환율 필드 없음.

## 6. 값 갱신 절차

1. 4절 출처(법령은 국가법령정보센터 현행 본문)를 다시 확인한다. 법령이 바뀌었으면 시행일을 확인한다.
2. `rules-kr.json`의 값, `sources[].version`·`checkedDate`, 최상위 `checkedDate`(출처 확인일 중 가장 늦은 날)와 `rulesVersion`(`KR-<checkedDate>`)을 고친다. 둘이 맞지 않으면 서버가 뜨지 않는다.
   값이 없는 필드(예: `maxBottles`, `baseAmountKrw`)도 키를 지우지 말고 `null`로 적는다. 키가 빠지거나 철자가 틀리면 서버가 뜨지 않는다.
3. 이 문서 2절·4절과 `DutyFreeRulesServiceTest`의 기대값을 고치고 `./gradlew test --tests "com.tripbler.backend.dutyfree.*"`를 실행한다.
4. 시행일이 미래인 개정은 시행일이 지난 뒤 반영한다(지금은 판 하나만 준다).
