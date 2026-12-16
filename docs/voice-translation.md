# 음성 번역 설계

번역 탭의 음성 버튼으로 여는 대화형 음성 번역 화면의 설계다. 백엔드 변경 없이 기존 [글 번역 API](../backend/docs/translation-text-api.md)를 쓴다.

- 상태: 2026-12-15 사용자 승인, 같은 날 앱에 구현. 자동 테스트로 확인했고, 실기기(Android·iOS)에서 확인하지 못한 항목은 [관련 파일과 검증](voice-translation/verification.md#unverified)에 있다.
- 이 문서는 구현된 코드를 기준으로 쓴다(2026-12-15 대조).
- 목업: [mockups/voice-translation.html](mockups/voice-translation.html). 가상 대화로 화면과 상태를 직접 눌러 볼 수 있다.

## 변경할 내용으로 찾기

| 문서 | 담당 범위 |
|---|---|
| [화면과 하단 메뉴](voice-translation/screen.md) | 화면 배치, 카드와 발음 버튼 모양, 마이크 버튼, 자동 스크롤 |
| [양방향 대화와 상태 관리](voice-translation/conversation.md) | 발화 언어 선택과 교대, 카드 생성, 발화 확정과 취소 |
| [음성 인식과 발음 재생](voice-translation/speech.md) | 기기 STT와 인식 실패 안내, 번역문 TTS, 플러그인과 플랫폼 설정 |
| [번역 실행과 오류 복구](voice-translation/translation.md) | 요청 충돌 방지, 서버·기기 번역, 번역 실패 안내와 재시도 |
| [관련 파일과 검증](voice-translation/verification.md) | 구현 파일, 테스트별 확인 범위, 실기기 미검증 항목과 제약 |

동작을 바꿀 때는 담당 문서에 규칙을 기록하고 다른 문서에서는 링크로 참조한다. 화면이 바뀌면 목업도 맞춘다. 검증 기록에는 실행한 테스트와 실기기에서 확인하지 못한 항목을 구분해 남긴다.

<a id="decisions"></a>

## 주요 결정
| # | 결정 |
|---|---|
| 1 | STT는 기기 음성 인식 `speech_to_text` 패키지를 쓴다(Android SpeechRecognizer, iOS SFSpeechRecognizer). |
| 2 | 마이크는 하나다. 발화가 끝날 때마다 다음 발화 언어를 반대 언어로 자동 교대하고, 사용자가 직접 바꿀 수도 있다. |
| 3 | 출발 언어가 자동 감지(`auto`)이면 마이크를 막고 출발 언어를 고르게 한다. 출발·도착 언어가 같으면 마이크를 막는다. |
| 4 | 마이크를 한 번 누르면 발화 하나를 인식하고, 말이 멈추면 자동으로 끝난다. |
| 5 | 번역 모델은 텍스트 번역 화면의 선택값(`translationModelProvider`)을 공유한다. 직접 고르지 않은 기본값이면 `auto`로 보내 서버가 정한다(`requestModelId`). 음성 화면에는 모델 선택기를 두지 않는다. |
| 6 | 대화 카드는 메모리에만 둔다. 앱을 종료하거나 로그인 세션이 바뀌면 비운다. 탭을 오가도 유지한다. |
| 7 | 언어·모델 변경은 새 카드부터 적용한다. 이미 만든 카드는 다시 번역하지 않는다. |

음성 인식 언어는 기기 STT가 locale을 고정해야 하므로 자동 감지하지 않는다(서버 STT가 필요해 범위 밖).
