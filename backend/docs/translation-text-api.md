# 글 번역 API

번역 기본 화면에 입력한 글을 번역한다. 앱은 `lib/services/text_translation_api_service.dart`에서 부른다.

## 1. 모델 목록 — `GET /api/v1/translation/models`

로그인 없이 부를 수 있다. 서버 설정만 읽고 외부 호출은 하지 않는다.

```json
{"models": [{"id": "gemini-3.1-flash-lite", "name": "Gemini 3.1 Flash-Lite", "provider": "gemini"}]}
```

- API 키가 있는 모델만 Gemini, GPT 순서로 나온다. 하나도 없으면 `{"models": []}`(200)이다.
- 모델 ID와 이름은 `application.properties`의 `translation.text.<제공자>.model`·`.name`이다. 앱은 이름과 ID를 갖지 않는다.
- `provider`는 앱이 마크를 고르는 데만 쓴다. 앱이 모르는 값이면 공통 아이콘을 쓴다.

## 2. 번역 — `POST /api/v1/translation`

```json
{"text": "Hello", "sourceLanguageCode": "en", "targetLanguageCode": "ko", "modelId": "auto"}
```
```json
{
  "sourceLanguageCode": "en",
  "targetLanguageCode": "ko",
  "translatedText": "안녕하세요",
  "usedModel": {"id": "gemini-3.1-flash-lite", "name": "Gemini 3.1 Flash-Lite", "provider": "gemini"}
}
```

| `modelId` | 동작 |
| --- | --- |
| 목록의 ID | 로그인해야 한다. 그 모델만 쓰고, 실패해도 다른 모델로 바꾸지 않는다. |
| `auto` | 목록 순서대로 시도하고 모두 실패하면 Google 번역을 쓴다. 로그인하지 않았거나 AI 호출 한도를 넘으면 바로 Google을 쓴다. |
| 없음(이전 앱) | Google 번역을 쓴다. |

- `usedModel`은 실제로 번역한 모델이다. Google이면 `{"id": "google-translate", "name": "Google 번역", "provider": "google"}`, 원본과 대상 언어가 같아 번역하지 않았으면 `null`이다.
- 원본과 대상 언어가 같아도 `modelId`는 검사한다.

| 상태 | code | 경우 |
| --- | --- | --- |
| 400 | `INVALID_REQUEST` | 글·언어 코드·모델 ID 형식이 틀림 |
| 400 | `TRANSLATION_MODEL_NOT_AVAILABLE` | 목록에 없는 모델. 앱은 목록을 다시 받고 첫 모델로 바꾼다. |
| 401 | `UNAUTHORIZED` | 로그인하지 않고 모델을 직접 고름 |
| 429 | `TOO_MANY_REQUESTS` | 직접 고른 모델의 호출 한도 초과, 또는 Google 번역의 호출 한도 초과(`auto`·`modelId` 없음, 로그인 여부와 무관). `Retry-After`에 기다릴 초를 담는다. |
| 503 | `TRANSLATION_PROVIDER_UNAVAILABLE` | 번역 서비스 실패 |

## 3. 호출 한도와 시간

- AI 모델 호출(자동은 시도마다): 사용자 1분 20회·하루 300회, IP 1분 40회·하루 900회, 서버 전체 1시간 600회·하루 4000회. 초기 설정값이다(`RateLimitBucket.TRANSLATION_TEXT_AI_*`).
- Google 번역 호출(`auto`의 대체와 `modelId` 없는 요청, 로그인 여부와 무관): IP 1분 150회·하루 600회, 서버 전체 1시간 1500회·하루 4000회. 초기 설정값이다(`RateLimitBucket.TRANSLATION_TEXT_GOOGLE_*`). 로그인 없이 부를 수 있는 유료 호출의 비용을 막는다.
  - 로그인하지 않은 사진 번역은 문단마다 한 번(최대 50번) 부르고 하나라도 실패하면 사진 전체가 실패한다. 1분 한도는 사진 3장분이다.
  - 횟수만 세고 글자 수는 세지 않는다. 요청 하나가 최대 5000자이므로 서버 전체 하루 상한은 최대 2000만 자다. 글자 기준 비용 상한은 Google Cloud의 일일 할당량으로 따로 정한다(배포 때).
  - 서버 전체 한도는 모두가 함께 쓴다. IP 3개로 1시간 한도를, 7개로 하루 한도를 채울 수 있고, 그동안 로그인하지 않은 번역은 429가 된다.
- 원본과 대상 언어가 같으면 세지 않는다.
- AI 출력은 4096 + 글자당 2토큰, 최대 16000토큰으로 제한한다. 넘어서 끊긴 응답은 실패로 본다.
- AI 호출 하나는 최대 약 35초(연결 5초 포함)다. 자동은 30초가 지나면 다음 모델을 시도하지 않는다. 최악은 약 73초이고 앱은 85초 기다린다.
- 글과 번역은 로그에 남기지 않는다.
