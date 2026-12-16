# 번역 실행과 오류 복구

[음성 번역 설계로 돌아가기](../voice-translation.md) · [목업 열기](../mockups/voice-translation.html)

주요 코드　`TranslationRunner` · `VoiceTranslationNotifier` · `TextTranslationNotifier`

<a id="requests"></a>

## 비동기 충돌 방지
| 번호 | 오르는 때 | 검사 |
|---|---|---|
| `_session` | 로그인 세션 변경, provider 해제 | 모든 STT 콜백과 번역 응답. 다르면 버린다. |
| `_listenId` | 듣기 시작, 최종 결과를 받아 확정, 취소, 결과 없이 끝남 | STT 결과·종료 콜백. 지난 듣기의 늦은 콜백은 버린다. 확정은 한 번만 일어난다. |
| `card.id` + `card.attempt` | 카드 생성, `retry` | 번역 응답은 같은 세션이고, 카드가 남아 있고, attempt가 같을 때만 그 카드에 반영한다. |

- 카드마다 요청이 독립이라 응답이 늦게 와도 자기 카드에만 들어간다. 카드 순서는 생성 순서로 고정한다.
- `retry`는 실패한 카드에서만 동작하고, 번역 중에는 무시해 중복 요청을 막는다. 카드에 저장된 언어·모델로 다시 보낸다([주요 결정](../voice-translation.md#decisions) 7). 다만 `TRANSLATION_MODEL_NOT_AVAILABLE`로 실패한 카드는 다시 시도할 때 선택돼 있는 모델(기본값이면 `auto`)로 보낸다(실패할 때 모델 목록을 다시 받아 둔다).

## TranslationRunner 분리
`lib/providers/translation/translation_runner.dart`: 번역 한 건의 실행만 맡고, 요청 정책은 갖지 않는다.

```dart
class TranslationRequest { text, source, target, modelId }
class TranslationRunner {
  /// 온라인 먼저, 연결 불가 시 기기 번역. 인증 재발급·로그인 없이 재요청 규칙 포함.
  /// 기기 번역은 앱 전체에서 한 번에 하나(공유 큐). isNeeded가 false면 시작 전에 멈춘다.
  Future<(TextTranslationResult, {bool onDevice})> run(TranslationRequest request,
      {required bool Function() isNeeded, VoidCallback? onDeviceStart});
}
final translationRunnerProvider = Provider<TranslationRunner>(...);
```
- `TextTranslationNotifier`에 있던 서버 요청, 기기 번역, 기기 번역 큐를 옮겼다. 글 번역의 동작은 그대로다.
- **텍스트 정책(최신 요청 유지)**: `TextTranslationNotifier`에 그대로 있다(`_requestId`, 입력 지연, `_completed` 재사용, 모델 목록 재요청). `isNeeded`로 `_isCurrent(requestId)`를 넘긴다.
- **음성 정책(카드별 독립 요청)**: `VoiceTranslationNotifier`가 카드마다 `isNeeded: () => 같은 세션 && 카드 존재 && attempt 같음`을 넘긴다. 카드끼리 서로 취소하지 않는다.
- 같은 언어이면 번역하지 않고 원문을 돌려주는 규칙도 Runner에 둔다(음성은 [주요 결정](../voice-translation.md#decisions) 3에 따라 이 경우를 미리 막는다).

## 번역 실패와 안내
발화를 확정한 뒤의 실패만 다룬다. 권한, 언어 미지원, 못 들음은 [인식 실패와 안내](speech.md#failures)에 있다.

카드에 남는 실패는 모두 "번역하지 못했어요" 다음 줄에 아래 문구를 보인다. 원문은 지우지 않고, 자동으로 다시 보내지 않는다.

| 상황 | 처리 |
|---|---|
| 번역 실패(서버 오류, 시간 초과 등) | API 오류 문구를 보인다. 문구를 알 수 없으면 "잠시 후 다시 시도해 주세요."를 보인다. |
| 호출 한도 초과(429) | 직접 고른 AI 모델의 호출 한도(사용자 1분 20회·하루 300회)를 넘은 경우다. 서버 문구 대신 "번역 요청 한도를 넘었어요. 잠시 후 다시 시도하거나 글 번역 화면에서 다른 모델을 골라 주세요."를 보인다. 모델을 바꿔도 이 카드의 다시 시도는 처음 모델을 쓰고, 새 카드부터 바꾼 모델을 쓴다. `auto`는 서버가 Google로 넘긴다. |
| 호출 한도 초과(429), 모델을 직접 고르지 않음 | 로그인하지 않았거나 기본값이라 `auto`로 보냈는데 AI 다음에 쓰는 Google 번역 한도(IP당 1분 150회·하루 600회, 서버 전체)까지 넘은 경우다. 모델 선택 안내 대신 서버 문구("요청이 너무 많습니다. 잠시 후 다시 시도해 주세요.")를 보인다. |
| 고른 모델이 사라짐(`TRANSLATION_MODEL_NOT_AVAILABLE`) | 서버 문구를 보이고 모델 목록을 다시 받는다. 다시 시도하면 그때 선택된 모델을 쓴다([요청 충돌 방지](#requests)). |
| 연결 불가 | Runner가 기기 번역으로 바꾸고, 완료되면 번역문 아래에 "기기 번역"을 보인다. 번역 중 문구는 온라인과 같다. |
| 연결 불가이고 언어팩 없음 | 어떤 언어팩이 필요한지 알리고 "다시 시도" 옆에 "언어팩 다운로드"를 둔다. 누르면 기존 언어팩 창이 열린다. |
| 5000자 초과 | 서버로 보내지 않고 "한 번에 5000자까지 번역할 수 있어요."를 보인다. |

## 관련 문서

[화면과 하단 메뉴](screen.md) · [양방향 대화와 상태 관리](conversation.md) · [음성 인식과 발음 재생](speech.md) · [관련 파일과 검증](verification.md)
