# 양방향 대화와 상태 관리

[음성 번역 설계로 돌아가기](../voice-translation.md) · [목업 열기](../mockups/voice-translation.html)

주요 코드　`VoiceTranslationNotifier` · `VoiceTranslationState` · `VoiceMicHint`

## 발화 언어와 양방향 대화
### 마이크 위 안내
말할 언어를 직접 바꾸는 버튼은 두지 않는다(2026-12-16 사용자 결정).

| 상황 | 모양 | 문구 | 누르면 |
|---|---|---|---|
| `idle`·`preparing` | 글자만 | "탭하여 말하기" | 없음 |
| `listening`·`stopping` | 글자만 | "○○로 듣는 중" | 없음 |
| 기기가 말할 언어를 인식하지 못함(`localeUnavailable`) | 자리만 비워 둠 | 없음 | 없음 |
| 출발 언어가 자동 감지 | 오류색 테두리 버튼 | "출발 언어를 골라 주세요" | 원문 언어 목록 |
| 두 언어가 같음 | 오류색 테두리 버튼 | "두 언어를 다르게 골라 주세요" | 번역 언어 목록 |

### 차례 교대
- 말할 차례(`speakingSource`)는 음성 상태에만 둔다. 차례가 바뀌어도 위쪽 언어 쌍은 그대로라 글 번역 화면의 방향이 뒤집히지 않는다.
- 발화가 확정되면 번역 응답을 기다리지 않고 바로 차례를 바꾼다. 그래서 앞 카드를 번역하는 중에도 상대가 말할 수 있다.
- 못 들음, 오류, 취소로 끝나면 차례를 바꾸지 않는다. 같은 사람이 다시 말하면 된다.
- 같은 사람이 이어서 말하려면 위쪽 언어 바꾸기 버튼(→)으로 언어를 맞바꾼다. 대기 중에는 다음에 들을 언어가 화면에 나오지 않고, 마이크를 누른 뒤에 보인다.

예(한국어 ⇄ 영어):

| 순서 | 말할 차례 | 일어나는 일 | 다음 차례 |
|---|---|---|---|
| 1 | 한국어 | "공항까지 얼마나 걸려요?" 확정 → 카드 1 번역 시작 | 영어 |
| 2 | 영어 | 상대가 답함 → 카드 2 번역 시작(카드 1과 따로 처리) | 한국어 |
| 3 | 한국어 | 아무 말도 하지 않음 → 카드 없이 안내 | 한국어 |
| 4 | 한국어 | 위쪽 언어 바꾸기 버튼(→)으로 언어를 맞바꿈(영어 ⇄ 한국어) | 영어 |

### 언어 바꾸기
- 언어 목록에는 자동 감지를 넣지 않는다. 반대쪽과 같은 언어를 고르면 맞바꾼다.
- 출발 언어가 자동 감지이면 언어 바꾸기 버튼을 누를 수 없다.
- 언어를 바꾸거나 맞바꾸면 듣던 말은 버린다. 이미 만든 카드는 그대로 두고 새 카드부터 새 언어를 쓴다.
- `speakingSource`는 언어를 바꿔도 유지한다. 출발 언어 차례에 언어 바꾸기 버튼을 누르면 새 출발 언어가 말할 언어가 된다.

## 상태와 데이터 모델
동작은 `lib/providers/translation/voice_translation_provider.dart`, 상태 클래스는 `voice_translation_state.dart`에 있다.

```dart
enum VoiceCardStatus { listening, translating, completed, failed }

@immutable
class VoiceCard {
  final int id;             // 카드 번호(생성 순서)
  final String sourceCode, targetCode;
  final String? modelId;    // 확정 시점에 직접 고른 모델. null이면 서버가 정한다(주요 결정 5·7)
  final String original;
  final bool incoming;      // 상대가 말해 번역을 받는 카드인지(파란색)
  final String? translated;
  final VoiceCardStatus status;
  final String? errorMessage;
  final bool rateLimited;       // 한도 초과 실패인지
  final bool needsLanguagePack; // 언어팩을 받으면 나아질 실패인지(언어팩 버튼 표시)
  final bool modelUnavailable;  // 고른 모델이 사라진 실패인지(재시도 때 지금 모델 사용)
  final TranslationModel? usedModel;
  final bool onDevice;
  final int attempt;        // 재시도 번호
}

enum VoiceListenStatus { idle, preparing, listening, stopping }
enum VoiceIssue { permissionDenied, unavailable, localeUnavailable }

@immutable
class VoiceTranslationState {
  final List<VoiceCard> cards;
  final VoiceListenStatus listen;
  final bool speakingSource;  // true: 출발 언어로 말할 차례
  final VoiceIssue? issue;    // 마이크를 쓸 수 없는 이유
  final String? issueLanguageCode;
  final VoiceNotice? notice;  // 짧은 안내(잘 듣지 못함 등). 같은 문구도 다시 보이게 번호를 붙인다
}
```

`VoiceTranslationNotifier`(autoDispose 아님: 앱이 켜져 있는 동안 카드 유지)의 공개 메서드:
- `toggle()`: 듣는 중이 아니면 시작하고, 듣는 중이면 확정(`stop`)한다.
- `cancelListening()`: 미확정 발화를 취소한다(화면 이탈 등).
- `retry(cardId)`: 실패한 카드를 다시 번역한다.

그 밖의 규칙:
- 로그인 세션이 바뀌면 카드, 차례, 안내를 모두 처음 상태로 되돌린다.
- 카드는 최대 100장(`VoiceTranslationNotifier.maxCards`)까지 둔다. 넘으면 가장 오래된 끝난(완료·실패) 카드부터 지우고, 듣는 중·번역 중 카드는 지우지 않는다.

## 발화 흐름과 번역 조건
1. `toggle()`: 언어 조건을 확인하고 `preparing`으로 바꾼 뒤 권한·인식 준비(`prepare`)와 locale을 확인한다. 이번 듣기의 번호 `_listenId`를 올리고 STT를 시작한다. `preparing`·`stopping` 중에 다시 누르면 무시한다.
2. 비어 있지 않은 첫 부분 결과가 오면 `listening` 카드를 만든다(빈 카드는 만들지 않음). 이후 부분 결과마다 `original`을 갱신한다.
3. 번역은 다음 두 경우에만 한다.
   - **정상 발화 종료**: 침묵으로 STT가 끝나 최종 결과가 온 경우
   - **마이크 재클릭**: `stop()` 뒤 최종 결과가 온 경우. 1.5초 안에 오지 않으면 플러그인이 마지막 부분 결과를 최종으로 보낸다.
4. 확정되면 카드를 `translating`으로 바꾸고, 발화 쪽을 즉시 반대로 바꾼 뒤 번역을 시작한다. 번역 응답은 기다리지 않는다.
5. 다음 경우에는 확정하지 않고 STT를 `cancel()`한다. 미확정 카드는 지우고 서버로 보내지 않는다.
   - 음성 화면을 벗어남(기본·카메라로 전환)
   - 다른 탭으로 이동
   - 앱이 백그라운드로 감(`AppLifecycleState.hidden/paused`). 권한 창이 뜰 때의 `inactive`에서는 취소하지 않는다.
   - 언어를 바꾸거나 맞바꿈
   - 로그인 세션 변경, provider 해제
6. 인식 오류가 나거나, 인식 결과가 없거나(`error_no_match`, `error_speech_timeout`, 빈 결과) 최종 결과 없이 끝나면 번역하지 않는다. 만들던 카드가 있으면 지우고 이유를 잠깐 안내한다([인식 실패와 안내](speech.md#failures)). 발화 쪽은 바꾸지 않는다.
7. 이미 확정된 카드의 번역은 화면 이탈·탭 이동 뒤에도 끝까지 받아 카드에 반영한다. 로그인 세션이 바뀌면 버린다.

<a id="listen-states"></a>

### 마이크 상태 전이(`VoiceListenStatus`)
안내 칸의 문구는 [인식 실패와 안내](speech.md#failures)에 있다.

```
            마이크             권한·언어 확인됨
   idle ───────────▶ preparing ───────────▶ listening ──마이크 다시──▶ stopping
    ▲                    │                     │                         │
    └────────────────────┴─────────────────────┴─────────────────────────┘
              확정 · 못 들음 · 오류 · 취소 · 4초 초과(stopping)
```

| 지금 | 일어난 일 | 다음 | 카드 | 차례 | 안내 |
|---|---|---|---|---|---|
| `idle` | 마이크 | `preparing` | 그대로 | 그대로 | 이전 `issue`를 지움 |
| `preparing` | 권한 거부, 인식 사용 불가, 언어 미지원 | `idle` | 그대로 | 그대로 | `issue` |
| `preparing` | 확인됨 | `listening` | 그대로 | 그대로 | 없음 |
| `listening` | 부분 결과 | `listening` | 처음이면 만들고, 다음부터 원문만 바꿈 | 그대로 | 없음 |
| `listening` | 마이크 | `stopping` | 그대로 | 그대로 | 없음 |
| `listening`·`stopping` | 최종 결과 | `idle` | `translating` | **바꿈** | 없음 |
| `listening`·`stopping` | 못 들음, 빈 결과, 결과 없이 끝남 | `idle` | 듣던 카드 지움 | 그대로 | 못 들음 |
| `listening`·`stopping` | 인식 오류 | `idle` | 듣던 카드 지움 | 그대로 | 인식 실패 |
| `listening`·`stopping` | 권한이 사라짐 | `idle` | 듣던 카드 지움 | 그대로 | 권한 `issue` |
| `stopping` | 4초 동안 결과 없음 | `idle` | 듣던 카드 지움 | 그대로 | 못 들음 |
| `idle` 아님 | 취소(위 발화 흐름 5번) | `idle` | 듣던 카드 지움 | 그대로 | 없음 |

### 카드 상태 전이(`VoiceCardStatus`)
```
   listening ──최종 결과──▶ translating ──성공──▶ completed
       │                      ▲     │
       ▼                   다시 시도  └──실패──▶ failed
   (카드 지움)                 └──────────────────┘
```
- 부분 결과 없이 최종 결과만 오면 `translating` 카드를 바로 만든다.
- `completed`에서 다른 상태로 가지 않는다. 카드 하나를 지우는 조작은 없다.

## 관련 문서

[화면과 하단 메뉴](screen.md) · [음성 인식과 발음 재생](speech.md) · [번역 실행과 오류 복구](translation.md) · [관련 파일과 검증](verification.md)
