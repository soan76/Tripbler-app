// flutter_test가 함께 가져오는 패키지다.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/providers/translation/voice_translation_provider.dart';

import '../helpers/fake_speech_recognition.dart';
import '../helpers/fake_text_translation_api.dart';
import '../helpers/voice_translation_harness.dart';

/// 음성 번역이 멈추거나 쌓이지 않게 하는 안전장치(설계 docs/voice-translation/conversation.md, speech.md).
void main() {
  test('기기 locale 목록을 읽다 실패하면 준비 중에 멈추지 않고 사용 불가를 알린 뒤 다시 누를 수 있다', () {
    runVoice((async, c, speech, api) {
      speech.localeError = Exception('locales');
      startVoice(async, c);
      expect(readVoice(c).listen, VoiceListenStatus.idle);
      expect(readVoice(c).issue, VoiceIssue.unavailable);
      expect(speech.localeIds, isEmpty);

      speech.localeError = null;
      startVoice(async, c);
      expect(readVoice(c).listen, VoiceListenStatus.listening);
      expect(readVoice(c).issue, isNull);
    });
  });

  test('확정 뒤 최종 결과도 끝 알림도 오지 않으면 잠시 뒤 듣기를 취소하고 안내한다', () {
    runVoice((async, c, speech, api) {
      startVoice(async, c);
      speech.say('멈춘 말');
      voiceOf(c).toggle();
      async.flushMicrotasks();
      expect(readVoice(c).listen, VoiceListenStatus.stopping);

      async.elapse(
        VoiceTranslationNotifier.stopTimeout - const Duration(milliseconds: 1),
      );
      expect(readVoice(c).listen, VoiceListenStatus.stopping);
      async.elapse(const Duration(milliseconds: 1));
      expect(readVoice(c).listen, VoiceListenStatus.idle);
      expect(readVoice(c).cards, isEmpty);
      expect(
        readVoice(c).notice?.message,
        VoiceTranslationNotifier.noSpeechMessage,
      );
      expect(speech.cancels, 1);
      expect(api.calls, isEmpty);
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('확정 뒤 결과가 제때 오거나 취소하면 안전장치 타이머는 아무것도 하지 않는다', () {
    runVoice((async, c, speech, api) {
      startVoice(async, c);
      voiceOf(c).toggle();
      async.flushMicrotasks();
      speech.finish('제때 온 말');
      async.flushMicrotasks();
      expect(async.pendingTimers, isEmpty, reason: '확정되면 타이머를 정리한다');

      // 차례가 바뀐 뒤 새 듣기를 확정 중에 취소해도 타이머를 정리한다.
      startVoice(async, c);
      speech.say('취소');
      voiceOf(c).toggle();
      async.flushMicrotasks();
      voiceOf(c).cancelListening();
      expect(async.pendingTimers, isEmpty);
      final notice = readVoice(c).notice;
      async.elapse(VoiceTranslationNotifier.stopTimeout);
      expect(readVoice(c).notice, same(notice));
      expect(readVoice(c).cards.single.original, '제때 온 말');
    });
  });

  test('확정 중에 provider가 정리되면 타이머도 정리한다', () {
    fakeAsync((async) {
      final speech = FakeSpeech();
      final c = voiceContainer(speech, FakeTextApi());
      async.flushMicrotasks();
      startVoice(async, c);
      voiceOf(c).toggle();
      async.flushMicrotasks();
      expect(async.pendingTimers, hasLength(1));
      c.dispose();
      async.flushMicrotasks();
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('카드가 상한을 넘으면 가장 오래된 끝난 카드부터 지우고 번역 중 카드는 남긴다', () {
    runVoice((async, c, speech, api) {
      api.hold = true;
      startVoice(async, c);
      speech.finish('번역 중');
      async.flushMicrotasks();
      api.hold = false;
      for (var i = 1; i < VoiceTranslationNotifier.maxCards; i++) {
        startVoice(async, c);
        speech.finish('말 $i');
        async.flushMicrotasks();
      }
      expect(readVoice(c).cards, hasLength(VoiceTranslationNotifier.maxCards));

      startVoice(async, c);
      speech.say('새 말');
      final cards = readVoice(c).cards;
      expect(cards, hasLength(VoiceTranslationNotifier.maxCards));
      expect(cards.first.original, '번역 중', reason: '번역 중 카드는 지우지 않는다');
      expect(cards[1].original, '말 2', reason: '가장 오래된 끝난 카드(말 1)를 지운다');
      expect(cards.last.status, VoiceCardStatus.listening);

      api.pending['번역 중']!.complete('done');
      async.flushMicrotasks();
      expect(readVoice(c).cards.first.translated, 'done');
    });
  });
}
