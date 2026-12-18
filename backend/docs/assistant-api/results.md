# 의도별 결과와 문구

[← AI 집사 API (1단계)](../assistant-api.md)

## 6. 문구 템플릿 (`message`)

서버는 문장 대신 `templateId`와 `values`를 보내고, 앱이 한국어 문구와 숫자 형식, 조사를 맞춘다. `values`의 숫자·이름·시각은 도구 결과에서만 채운다.

`values`의 문자열(장소 이름·라벨, 번역문, `answer.text` 등)은 서버가 제어 문자, 양방향 제어 문자, 폭 없는 공백 같은 보이지 않는 서식 문자를 지워 보낸다. 줄바꿈 `\n`과 이모지·문자 조합용 ZWJ·ZWNJ는 남긴다. 태그 문자(U+E0020–U+E007F)는 깃발 U+1F3F4 바로 뒤의 RGI 지역 깃발 3종(잉글랜드 `gbeng`·스코틀랜드 `gbsct`·웨일스 `gbwls`, 종결 U+E007F까지)일 때만 남기고, 형식이 맞더라도 그 밖의 태그 문자는 모두 지운다. 답변을 800자로 자른 뒤에도 같은 정리를 한 번 더 한다. 번역문(`translatedText`)만 방향 표시 LRM·RLM·ALM(U+200E, U+200F, U+061C)을 남기고, 내장·재정의·격리 제어(U+202A–U+202E, U+2066–U+2069)는 지운다. 정리 뒤 빈 문자열은 `null`로 보낸다. `actions[].data`의 장소 이름·주소는 장소 API가 같은 규칙으로 정리한 값이다([places-api/endpoints.md](../places-api/endpoints.md)).

| `templateId` | `values` | 쓰는 때 |
| --- | --- | --- |
| `answer.text` | `text` | LLM이 쓴 답변(일반 질문, 결과 설명) |
| `greeting.default` | | 인사 |
| `place.found` / `place.showFailed` | `count`, `label` / 없음 | 지도 표시 성공 / 실패 |
| `place.empty` | `label` | 검색 결과 0건, 반경 안 결과 0건 |
| `place.detail` | `name`, `address`, `rating`, `openingHours` | 장소 상세. `rating`이 `null`이면 "정보 없음", 영업시간은 `place.hours`와 같은 기준 |
| `place.hours` | `name`, `openingHours` | 영업시간을 물었을 때([7절](#7-의도별-결과)). 모르는 값은 "확인할 수 없어요"로 안내 |
| `exchange.converted` / `exchange.calculateFailed` | 없음(앱이 `data`와 계산 값으로 채움) / 없음 | 환산 성공 / 실패 |
| `exchange.rate` | `base`, `target`, `rate`, `rateDate`, `fetchedAt`, `stale`, `source` | 환율 조회 |
| `crypto.price` | `symbol`, `currency`, `price`, `fetchedAt`, `stale` | 시세 조회 |
| `translation.result` | `sourceLanguageCode`, `targetLanguageCode`, `translatedText`, `usedModelName` | 번역. 번역문은 제어·방향 재정의 문자는 지우되 LRM·RLM·ALM은 남긴다(위 정리 규칙) |
| `app.opened` / `app.openFailed` | `target` / `target` | 화면 열기 성공 / 실패 |
| `ask.region`, `ask.placeType`, `ask.place`, `ask.amount`, `ask.currency`, `ask.coin`, `ask.translationText`, `ask.targetLanguage`, `ask.target`, `ask.location`, `ask.reference`, `ask.rephrase` | `text`(사용자가 쓴 표현, 없으면 `null`) | 되묻기 |
| `ask.continue`, `ask.openScreen` | `intent` / `target` | 남은 작업, 대안 제안 |
| `ask.gaveUp`, `pending.declined` | 없음 | 되묻기 중단, 거절 |
| `choice.currency`, `choice.place`, `choice.accept`, `choice.decline` | `currency` / `name`, `address` / 없음 | 선택지 |
| `unsupported.outOfScope`, `unsupported.realtime`, `unsupported.notYet`, `unsupported.refused`, `unsupported.cryptoCurrency`, `unsupported.coin`, `unsupported.language` | `text` | 할 수 없는 요청 |
| `error.<errorCode>` | 없음 | `failed`의 안내. 예: `error.ASSISTANT_TIMEOUT` |

앱이 모르는 `templateId`를 받으면 상태에 맞는 기본 문구를 보여 준다. 템플릿을 추가해도 `actionsVersion`은 올리지 않는다.

## 7. 의도별 결과

| 의도 | 성공 | 부를 서비스와 주의점 |
| --- | --- | --- |
| `place.search` | `needs_app_action` + `map.showPlaces` | `PlaceService.searchText`. 지역을 검색어에 넣고 좌표 없이 부른다 |
| `place.nearby` | `needs_input`(`location`) → `needs_app_action` + `map.showPlaces` | `PlaceService.searchText`(좌표 포함). `searchNearby`는 쓰지 않는다 |
| `place.detail` | `completed` + `place.detail`, 보조 지시 `map.showPlaceDetail` | `PlaceService.getPlaceDetails`. 영업시간을 물었으면 `place.detail` 대신 `place.hours`로 답한다 |
| `exchange.convert` | `needs_app_action` + `exchange.calculate` | `ExchangeService.getRates`. 두 통화가 같으면 부르지 않고 `ask.currency`로 묻는다 |
| `exchange.rate` | `completed` + `exchange.rate` | 위와 같다 |
| `crypto.price` | `completed` + `crypto.price` | `CryptoService.getCurrentPrice`. **KRW만** 지원한다. 다른 통화를 말하면 `unsupported.cryptoCurrency`, 선호 통화가 다르면 KRW로 답한다 |
| `translate.text` | `completed` + `translation.result` | `TranslationService.translate`(`modelId: "auto"`, 원문 `auto`). 이 서비스가 쓰는 AI 호출은 집사의 LLM 호출 상한 3회에 세지 않고 기존 번역 한도를 따른다 |
| `app.open` | `needs_app_action` + `tab.open` 또는 `screen.open` | 없음 |
| `general.question` | `completed` + `answer.text` | 집사 LLM |
| `greeting` | `completed` + `greeting.default` | 없음 |
| `unsupported`, 3단계 의도 | `unsupported` | 일정·면세 요청은 `unsupported.notYet`과 탭 열기 제안(`ask.openScreen`) |

- **"거기 몇 시까지 해?"**: `place.hours`로 종료·재개 시각, 브레이크 타임, 24시간 영업, 자정 이후 영업을 답한다. 답 예시는 아래 표와 같다.
  - `openingHours`의 형식, 계산 규칙, 문구 기준은 [places-api.md](../places-api.md)의 "영업시간" 절이다. 백엔드가 장소 현지 시간으로 계산한 값을 그대로 쓰고, LLM은 시각을 계산하거나 만들지 않는다.
  - 요청 하나에 장소 상세 조회는 한 번이다. 영업시간을 찾으려고 인터넷 검색이나 다른 API를 쓰지 않는다.
  - 정보가 부족해도 조회가 성공했으면 `completed`다. 모르는 부분만 확인할 수 없다고 말한다. 조회 실패는 `failed`다.
- 번역 서비스의 자동 선택은 20초를 넘길 수 있다(AI 한 번의 읽기 제한 30초). 집사 요청은 20초에서 `ASSISTANT_TIMEOUT`으로 끝내고 늦은 번역 결과는 버린다.
- 도구 입력은 기존 컨트롤러와 같은 검증을 거친다. 특히 검색어 정리와 1~100자 확인은 `PlaceController` 안에 있어, 구현할 때 함께 쓰는 위치로 옮긴다.

`place.hours` 답 예시:

| 상황 | 답 |
| --- | --- |
| 영업 중 | "○○은 오늘 22:00까지 해요." |
| 자정 이후까지 영업 | "○○은 내일 02:00까지 해요." |
| 영업 중, 브레이크 타임 있음 | "15:00부터 브레이크 타임이고, 17:00에 다시 열어 22:00까지 해요." |
| 브레이크 타임 | "지금은 브레이크 타임이에요. 17:00에 다시 열어 22:00까지 해요." |
| 24시간 영업 | "○○은 24시간 영업해요." |
| 영업 종료 | "지금은 영업이 끝났어요. 내일 11:00에 열어요." |
| 종료 시각 모름 | "지금 영업 중이지만 몇 시까지 하는지는 확인할 수 없어요." |
| 여는 시각 모름 | "지금은 영업이 끝났고, 언제 다시 여는지는 확인할 수 없어요." |
| 영업 여부도 모름 | "○○의 영업시간을 확인할 수 없어요." |

시각은 장소 현지 시간이다.
