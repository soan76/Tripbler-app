# 음성 인식과 발음 재생

[음성 번역 설계로 돌아가기](../voice-translation.md) · [목업 열기](../mockups/voice-translation.html)

주요 코드　`SpeechRecognitionService` · `voice_playback_provider.dart` · `text_to_speech_service.dart`

## STT 서비스
`lib/services/speech_recognition_service.dart`: `speech_to_text`를 감싼다. 테스트에서는 provider override로 가짜를 쓴다.

```dart
class SpeechRecognitionService {
  Future<SpeechAvailability> prepare();      // 권한 요청 + 준비: available / permissionDenied / unavailable
  Future<String?> localeFor(String languageCode); // ko→ko_KR 등, 기기 지원 locale 중 일치
  Future<void> listen({required String localeId,
      required void Function(SpeechEvent event) onEvent});
      // SpeechPartial(text) / SpeechFinal(text) / SpeechDone() / SpeechFailure(noSpeech, permissionDenied)
  Future<void> stop();    // 확정: 마지막 결과를 최종으로 받는다
  Future<void> cancel();  // 취소: 결과를 버린다
}
```
- listen 옵션: 부분 결과 켜기, `ListenMode.confirmation`, `cancelOnError`, `pauseFor` 3초, `listenFor` 60초. 멈춘 뒤 최종 결과가 늦으면 플러그인의 `finalTimeout`(1.5초)이 마지막 부분 결과를 최종으로 보낸다.
- 권한은 `speech_to_text`의 `initialize`가 직접 묻는다(iOS는 마이크·음성 인식 둘 다). `permission_handler`는 설정 열기(`openAppSettings`)에만 쓴다. 그래서 iOS `permission_handler` 권한 매크로 설정이 필요 없다.
- locale 대응: `ko→ko-KR`, `en→en-US`, `ja→ja-JP`, `zh→zh-CN`. 기기 목록에 없으면 같은 언어 접두어의 다른 locale을 쓰고, 그것도 없으면 언어 미지원으로 안내한다([인식 실패와 안내](#failures)).
- 오류 구분: `error_no_match`·`error_speech_timeout`은 못 들음(`noSpeech`), `error_permission`·`error_insufficient_permissions`는 권한 없음, 나머지는 인식 실패다.
- 인식 결과(글)는 로그에 남기지 않는다.

<a id="failures"></a>

### 인식 실패와 안내
발화를 확정하기 전의 실패다. 카드와 말할 차례가 어떻게 되는지는 [마이크 상태 전이](conversation.md#listen-states)에 있다.

| 상황 | 처리 |
|---|---|
| 마이크·음성 인식 권한 거부 | 처음 마이크를 누를 때 `speech_to_text`가 권한을 묻는다. 거부되면 "음성 번역을 하려면 마이크와 음성 인식 권한이 필요해요."와 "설정 열기"를 보인다. 마이크는 누를 수 있고, 누르면 다시 확인한다(Android는 영구 거부 전이면 다시 묻는다). 안내는 다음에 마이크를 누를 때까지 남는다. |
| 음성 인식 사용 불가 | "이 기기에서는 음성 인식을 쓸 수 없어요."를 보인다. 마이크는 누를 수 있고, 누르면 다시 확인한다. |
| 기기가 말할 언어를 인식하지 못함 | "이 기기에서는 ○○ 음성 인식을 쓸 수 없어요. 위쪽에서 언어를 바꿔 주세요."를 보이고 마이크를 막는다. 위쪽에서 언어를 바꾸거나 맞바꾸면 안내를 지우고 마이크를 다시 연다. |
| 못 들음(`noSpeech`, 빈 결과, 최종 결과 없이 끝남) | "잘 듣지 못했어요. 다시 말해 주세요."를 짧게 안내한다. |
| 인식 실패(그 밖의 오류) | "음성을 인식하지 못했어요. 다시 시도해 주세요."를 짧게 안내한다. |
| 확정 후 응답 없음 | 마이크를 다시 눌러 확정한 뒤 4초(`stopTimeout`) 안에 최종 결과나 끝 알림이 오지 않으면 듣기를 취소하고 못 들음과 같이 안내한다. |
| locale 목록 조회 실패 | 음성 인식 사용 불가와 같이 안내한다. 빈 locale 목록은 저장하지 않고 다음에 다시 묻는다. |
| 앞 듣기의 늦은 끝 알림 | 앞 듣기가 끝 알림 없이 끊긴 채 새로 들으면, 새 듣기가 시작(listening 상태)될 때까지 끝 알림을 버린다. 2초(`staleEndWait`) 안에 시작되지 않으면 버린 마지막 알림을 새 듣기의 실패로 알린다. 새 듣기 시작 뒤에 도착하는 앞 듣기의 알림은 구분할 수 없다. |
| 취소 실패 | 플랫폼 취소가 예외를 던져도 정리 경로를 막지 않도록 로그(예외 종류)만 남긴다. |

<a id="playback"></a>

## 번역문 발음 듣기
번역이 끝난 카드에서 번역문을 번역 언어의 기기 음성으로 듣는다. 자동으로 읽지 않고 버튼을 눌렀을 때만 읽는다.

| 상태 | 누르면 |
|---|---|
| 읽지 않음 | 읽기 시작. 다른 카드를 읽고 있으면 그 카드는 멈춘다 |
| 읽는 중 | 멈춤 |
| 마이크를 쓰는 중(`idle` 아님) | 무시 |

- 버튼의 모양과 낭독 문구는 [발음 듣기 버튼](screen.md#play-button)에 있다.
- 읽는 중에 마이크를 누르면 소리가 멎은 뒤(최대 0.5초) 듣기를 시작한다. 스피커 소리를 발화로 인식하지 않기 위해서다.
- 화면 이탈, 탭 이동, 백그라운드, 로그인 세션 변경, 읽던 카드가 사라질 때 멈춘다. 언어를 바꿔도 읽던 글은 끝까지 읽는다.
- 기기에 그 언어 음성이 없으면 "이 기기에는 이 언어의 음성이 없어요. 기기의 음성 설정을 확인해 주세요.", 재생에 실패하면 "발음을 재생하지 못했어요. 다시 시도해 주세요."를 2초 동안 안내한다.
- 음성 엔진이 응답하지 않을 때를 대비해 제한 시간을 둔다. 10초 안에 읽기가 시작되지 않으면 실패로 안내하고, 시작된 뒤에는 10초 + 글자당 0.5초가 지나면 끝난 것으로 본다.
- 플러그인 알림에는 어느 글의 것인지 표시가 없다. 그래서 새 글의 시작 알림 전에 온 완료·취소 알림은 앞 글의 것으로 보고 버린다.
- 상태는 `VoicePlaybackNotifier`(`voice_playback_provider.dart`), 기기 음성은 `TextToSpeechService`(`flutter_tts`)가 맡는다. 앱 언어는 `ko-KR`, `en-US`, `ja-JP`, `zh-CN`으로 읽는다.

<a id="platform"></a>

## 플랫폼 설정
- `pubspec.yaml`: `speech_to_text`, `flutter_tts`를 추가한다. `flutter_tts` 4.2.5의 Android 빌드 설정이 AGP 9 Built-in Kotlin과 맞지 않아 `packages/flutter_tts`에 내려받아 `android/build.gradle`만 고쳐 쓴다(`dependency_overrides`).
- Android `<queries>`에 `android.intent.action.TTS_SERVICE`도 넣는다.
- Android `AndroidManifest.xml`: `RECORD_AUDIO` 권한, Android 11 이상용 `<queries><intent><action android:name="android.speech.RecognitionService"/></intent></queries>`
- iOS `Info.plist`: `NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription`. 권한 요청은 `speech_to_text`가 하므로 `permission_handler` 매크로는 필요 없다.

## 관련 문서

[화면과 하단 메뉴](screen.md) · [양방향 대화와 상태 관리](conversation.md) · [번역 실행과 오류 복구](translation.md) · [관련 파일과 검증](verification.md)
