// flutter_test가 함께 가져오는 패키지다.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart';
import 'package:tripbler/providers/translation/voice_translation_provider.dart';
import 'package:tripbler/services/speech_recognition_service.dart';
import 'package:tripbler/services/text_to_speech_service.dart';

import 'fake_auth_notifier.dart';
import 'fake_speech_recognition.dart';
import 'fake_text_to_speech.dart';
import 'fake_text_translation_api.dart';
import 'text_translation_harness.dart' show FakeTextOffline;

typedef VoiceBody =
    void Function(
      FakeAsync async,
      ProviderContainer c,
      FakeSpeech speech,
      FakeTextApi api,
    );

/// 가짜 STT·번역 API로 음성 번역 provider를 준비한다. 언어 쌍은 [source] → [target]이다.
ProviderContainer voiceContainer(
  FakeSpeech speech,
  FakeTextApi api, {
  String source = 'ko',
  String target = 'en',
  FakeTts? tts,
}) {
  final c = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      authProvider.overrideWith(FakeAuthNotifier.new),
      textTranslationApiServiceProvider.overrideWithValue(api),
      authorizedRequestRunnerProvider.overrideWithValue(
        <T>(Future<T> Function(String) request) => request('Bearer t'),
      ),
      offlinePhotoTranslationProvider.overrideWithValue(FakeTextOffline()),
      speechRecognitionServiceProvider.overrideWithValue(speech),
      textToSpeechServiceProvider.overrideWithValue(tts ?? FakeTts()),
    ],
  );
  c.listen(voiceTranslationProvider, (_, _) {});
  c.listen(translationModelProvider, (_, _) {});
  // 화면의 모델 선택기처럼 목록을 구독해 다시 받기(invalidate)가 바로 요청되게 한다.
  c.listen(translationModelListProvider, (_, _) {});
  c
      .read(photoTranslationProvider.notifier)
      .changeLanguages(source: source, target: target);
  return c;
}

/// 가짜 시간 안에서 [body]를 실행하고 끝나면 provider를 정리한다.
void runVoice(VoiceBody body, {String source = 'ko', String target = 'en'}) {
  fakeAsync((async) {
    final speech = FakeSpeech();
    final api = FakeTextApi();
    final c = voiceContainer(speech, api, source: source, target: target);
    async.flushMicrotasks();
    body(async, c, speech, api);
    c.dispose();
    async.flushMicrotasks();
  });
}

VoiceTranslationState readVoice(ProviderContainer c) =>
    c.read(voiceTranslationProvider);

VoiceTranslationNotifier voiceOf(ProviderContainer c) =>
    c.read(voiceTranslationProvider.notifier);

/// 마이크를 눌러 듣기를 시작한다.
void startVoice(FakeAsync async, ProviderContainer c) {
  voiceOf(c).toggle();
  async.flushMicrotasks();
}
