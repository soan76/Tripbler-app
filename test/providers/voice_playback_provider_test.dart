import 'dart:async';

// flutter_test가 함께 가져오는 패키지다.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/providers/translation/voice_playback_provider.dart';
import 'package:tripbler/providers/translation/voice_translation_provider.dart';
import 'package:tripbler/services/text_to_speech_service.dart';

import '../helpers/fake_speech_recognition.dart';
import '../helpers/fake_text_to_speech.dart';
import '../helpers/fake_text_translation_api.dart';
import '../helpers/voice_translation_harness.dart';

void _run(
  void Function(FakeAsync, ProviderContainer, FakeSpeech, FakeTts) body,
) {
  fakeAsync((async) {
    final speech = FakeSpeech();
    final tts = FakeTts();
    final c = voiceContainer(speech, FakeTextApi(), tts: tts);
    c.listen(voicePlaybackProvider, (_, _) {});
    async.flushMicrotasks();
    for (final text in ['안녕하세요', 'hello']) {
      startVoice(async, c);
      speech.finish(text);
      async.flushMicrotasks();
    }
    body(async, c, speech, tts);
    c.dispose();
    async.flushMicrotasks();
  });
}

VoicePlaybackState _state(ProviderContainer c) => c.read(voicePlaybackProvider);

void main() {
  test('카드마다 번역된 언어로 읽고, 다른 카드를 누르면 앞 카드를 멈춘다', () {
    _run((async, c, speech, tts) {
      final [first, second] = readVoice(c).cards;
      final playback = c.read(voicePlaybackProvider.notifier);
      playback.toggle(first);
      async.flushMicrotasks();
      expect(_state(c).cardId, first.id);
      playback.toggle(second);
      async.flushMicrotasks();
      // 앞 카드가 멈춘 늦은 결과가 새 재생을 지우지 않는다.
      expect(_state(c).cardId, second.id);
      expect([for (final (_, language) in tts.spoken) language], ['en', 'ko']);

      tts.end(SpeakResult.completed);
      async.flushMicrotasks();
      expect(_state(c).cardId, isNull);
      expect(_state(c).notice, isNull);
    });
  });

  test('실패하면 안내하고, 다시 읽을 수 있다', () {
    _run((async, c, speech, tts) {
      final card = readVoice(c).cards.first;
      final playback = c.read(voicePlaybackProvider.notifier);
      playback.toggle(card);
      tts.end(SpeakResult.failed);
      async.flushMicrotasks();
      expect(_state(c).cardId, isNull);
      expect(_state(c).notice?.message, VoicePlaybackNotifier.failedMessage);
      playback.toggle(card);
      async.flushMicrotasks();
      expect(_state(c).cardId, card.id);
      expect(_state(c).notice, isNull);
    });
  });

  test('읽는 중에 마이크를 누르면 소리가 멎은 뒤에 듣기를 시작한다', () {
    _run((async, c, speech, tts) {
      c.read(voicePlaybackProvider.notifier).toggle(readVoice(c).cards.first);
      async.flushMicrotasks();
      final listens = speech.localeIds.length;
      tts.stopGate = Completer<void>();
      startVoice(async, c);
      expect(_state(c).cardId, isNull);
      expect(readVoice(c).listen, VoiceListenStatus.preparing);
      expect(speech.localeIds, hasLength(listens));
      tts.stopGate!.complete();
      async.flushMicrotasks();
      expect(speech.localeIds, hasLength(listens + 1));
      expect(readVoice(c).listen, VoiceListenStatus.listening);
    });
  });

  test('소리가 멎기를 기다리다 취소하면 듣기를 시작하지 않는다', () {
    _run((async, c, speech, tts) {
      final prepares = speech.prepares;
      tts.stopGate = Completer<void>();
      startVoice(async, c);
      voiceOf(c).cancelListening();
      tts.stopGate!.complete();
      async.flushMicrotasks();
      expect(speech.prepares, prepares);
      expect(readVoice(c).listen, VoiceListenStatus.idle);
    });
  });
}
