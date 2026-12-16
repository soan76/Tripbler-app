# 관련 파일과 검증

[음성 번역 설계로 돌아가기](../voice-translation.md) · [목업 열기](../mockups/voice-translation.html)

주요 코드　`test/providers` · `test/services` · `test/screens`

## 관련 파일
**신규**
- `lib/services/speech_recognition_service.dart`, `text_to_speech_service.dart`
- `lib/providers/translation/voice_playback_provider.dart`
- `packages/flutter_tts/`([플랫폼 설정](speech.md#platform))
- `lib/providers/translation/translation_runner.dart`
- `lib/providers/translation/voice_translation_provider.dart`, `voice_translation_state.dart`
- `lib/screens/voice_translation_screen.dart`
- `lib/widgets/translation/voice/voice_translation_card.dart`
- `lib/widgets/translation/voice/voice_mic_hint.dart`: 마이크 위 안내
- 언어 선택 공통 함수: 기본 화면의 `_pickLanguage`/`_swapLanguages`를 옮겼다(`lib/widgets/translation/translation_language_picker.dart`).
- 테스트: `test/providers/translation_runner_test.dart`, `voice_translation_provider_test.dart`, `voice_translation_recovery_test.dart`, `test/services/speech_recognition_service_test.dart`, `test/screens/voice_translation_screen_test.dart`, `test/widgets/translation/translation_language_label_test.dart`
- 테스트: `test/providers/voice_playback_provider_test.dart`, `test/services/text_to_speech_service_test.dart`
- 테스트 도우미: `test/helpers/fake_speech_recognition.dart`, `fake_text_to_speech.dart`, `voice_translation_harness.dart`

**수정**
- `lib/providers/translation/translation_home_provider.dart`: view enum
- `lib/providers/translation/text_translation_provider.dart`: Runner 사용
- `lib/screens/translation_home_screen.dart`, `translation_tab_screen.dart`, `main_screen.dart`
- `lib/widgets/navigation/navigation_capture_controller.dart`, `bottom_menu_capture_marks.dart`, `bottom_menu_surface.dart`, `lib/widgets/bottom_tab_bar.dart`
- `pubspec.yaml`, `pubspec.lock`, `android/app/src/main/AndroidManifest.xml`, `ios/Runner/Info.plist`, macOS·Windows 플러그인 등록 파일(자동 생성)
- 기존 테스트 `main_screen_capture_test`, `main_screen_translation_tab_qa_test`, `translation_home_screen_test`

카메라 화면(`photo_translation_screen.dart`)은 바꾸지 않았다. `kind`의 기본값이 `camera`라 그대로 동작한다.

**백엔드: 변경 없음.**

## 테스트별 확인 범위
| 범위 | 테스트 |
|---|---|
| Runner: 같은 언어, 요청별 중단, 기기 번역 순서 | `translation_runner_test` |
| 발화·차례·취소·카드별 번역·재시도·한도·모델 사라짐·세션 변경·언어 변경·권한 | `voice_translation_provider_test` |
| 멈춤 복구, 4초 제한, 카드 100장 | `voice_translation_recovery_test` |
| 늦은 끝 알림, 취소 실패, 빈 locale 목록 | `speech_recognition_service_test` |
| 화면 문구, 마이크 위 안내, 자동 감지 차단, 권한 안내, 화면 이탈 취소, 자동 스크롤, 320 × 480 글자 2배와 740 × 340의 긴 카드, 카드와 권한 안내가 함께 있는 작은 화면 | `voice_translation_screen_test` |
| 발음 듣기: 언어, 카드 바꿈, 실패, 마이크·화면 이탈 때 멈춤, 늦은 끝 알림 | `voice_playback_provider_test`, `text_to_speech_service_test`, `voice_translation_screen_test` |
| 상대가 말한 카드의 색, 언어를 맞바꿔도 색 유지 | `voice_translation_provider_test`, `voice_translation_screen_test` |
| 언어 이름 표시(모르는 코드 포함) | `translation_language_label_test` |
| 하단 메뉴 마이크, 뒤로 가기 | `main_screen_capture_test` |

<a id="unverified"></a>

## 실기기 미검증
Android·iOS 실기기에서 다음을 확인하지 않았다.
- 실제 음성 인식과 권한 창, 백그라운드로 갈 때의 취소
- 네 언어의 발음 소리, iOS에서 듣기 직후의 재생
- 제한 시간이 알맞은지: 확정 대기 4초, 늦은 끝 알림 2초, 재생 시작 10초와 글자당 0.5초

## 남은 제한
- 기기 STT의 정확도와 침묵 판정 시간은 기기·OS마다 다르다. Android는 `pauseFor`를 무시하는 기기가 있다.
- Android 일부 기기는 음성 인식에 네트워크가 필요하다. 오프라인이면 인식부터 실패할 수 있다.
- 같은 사람이 연달아 말하면 자동 교대가 틀리므로 위쪽 언어 바꾸기 버튼(→)으로 언어를 맞바꿔야 한다.
- 안내가 카드 목록 위에 뜨면 목록이 그만큼 짧아져 마지막 카드 아래쪽이 가려질 수 있다. 이때는 자동으로 스크롤하지 않는다.
- 발음의 품질과 지원 언어는 기기에 깔린 음성 엔진에 달려 있다.
- `flutter_tts`의 Windows 빌드는 `nuget.exe`가 필요하다. 앱의 대상은 Android·iOS다.

## 관련 문서

[화면과 하단 메뉴](screen.md) · [양방향 대화와 상태 관리](conversation.md) · [음성 인식과 발음 재생](speech.md) · [번역 실행과 오류 복구](translation.md)
