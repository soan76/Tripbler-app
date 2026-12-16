import 'dart:async';

// flutter_test가 함께 가져오는 패키지다.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:tripbler/services/text_to_speech_service.dart';

/// flutter_tts 가짜. 테스트가 [onComplete]·[onCancel]·[onError]를 직접 부른다.
class _Plugin extends Fake implements FlutterTts {
  final List<String> calls = [];
  int languageResult = 1;
  bool speakThrows = false;

  /// 음성 엔진이 멈춰 호출이 끝나지 않는 상황.
  bool hangs = false;
  VoidCallback onStart = () {};
  Completer<void>? categoryGate;
  int categories = 0;
  late VoidCallback onComplete;
  late VoidCallback onCancel;
  late ErrorHandler onError;

  @override
  void setStartHandler(VoidCallback callback) => onStart = callback;
  @override
  Future<dynamic> setIosAudioCategory(
    IosTextToSpeechAudioCategory category,
    List<IosTextToSpeechAudioCategoryOptions> options, [
    IosTextToSpeechAudioMode mode = IosTextToSpeechAudioMode.defaultMode,
  ]) async {
    categories++;
    await categoryGate?.future;
  }

  @override
  Future<dynamic> setSharedInstance(bool sharedSession) async => 1;
  @override
  void setCompletionHandler(VoidCallback callback) => onComplete = callback;
  @override
  void setCancelHandler(VoidCallback callback) => onCancel = callback;
  @override
  void setErrorHandler(ErrorHandler handler) => onError = handler;

  @override
  Future<dynamic> setLanguage(String language) async {
    calls.add('language $language');
    if (hangs) await Completer<void>().future;
    return languageResult;
  }

  @override
  Future<dynamic> speak(String text, {bool focus = false}) async {
    calls.add('speak $text');
    if (speakThrows) throw PlatformException(code: 'tts');
    return 1;
  }

  @override
  Future<dynamic> stop() async {
    calls.add('stop');
    if (hangs) await Completer<void>().future;
  }
}

void main() {
  late _Plugin plugin;
  late int created;
  late TextToSpeechService service;
  late List<SpeakResult> results;

  setUp(() {
    plugin = _Plugin();
    created = 0;
    results = [];
    service = TextToSpeechService(
      createTts: () {
        created++;
        return plugin;
      },
    );
  });

  void speak(FakeAsync async, String text, String code) {
    service.speak(text, code).then(results.add);
    async.flushMicrotasks();
  }

  test('지역이 붙은 언어로 읽고, 끝나면 완료로 알린다', () {
    fakeAsync((async) {
      speak(async, 'hi', 'en');
      expect(plugin.calls, ['language en-US', 'speak hi']);
      expect(results, isEmpty);
      plugin.onStart();
      plugin.onComplete();
      async.flushMicrotasks();
      expect(results, [SpeakResult.completed]);
    });
  });

  test('기기에 음성이 없는 언어면 읽지 않는다', () {
    fakeAsync((async) {
      plugin.languageResult = 0;
      speak(async, 'hi', 'en');
      expect(plugin.calls, ['language en-US']);
      expect(results, [SpeakResult.languageUnavailable]);
    });
  });

  test('플러그인 오류와 예외는 실패로 알린다', () {
    fakeAsync((async) {
      speak(async, 'hi', 'en');
      plugin.onError('error');
      async.flushMicrotasks();
      plugin.speakThrows = true;
      speak(async, 'hi', 'en');
      expect(results, [SpeakResult.failed, SpeakResult.failed]);
    });
  });

  test('멈춤은 기기의 취소 알림까지 기다리고, 오지 않으면 제한 시간 뒤에 끝난다', () {
    fakeAsync((async) {
      speak(async, 'hi', 'en');
      var stopped = false;
      service.stop().then((_) => stopped = true);
      async.flushMicrotasks();
      expect(results, [SpeakResult.stopped]);
      expect(stopped, isFalse);
      plugin.onCancel();
      async.flushMicrotasks();
      expect(stopped, isTrue);

      speak(async, 'hi', 'en');
      stopped = false;
      service.stop().then((_) => stopped = true);
      async.elapse(TextToSpeechService.stopTimeout);
      expect(stopped, isTrue);
    });
  });

  test('이어서 읽으면 앞 글이 멎은 뒤 시작하고, 앞 글의 취소 알림이 새 글을 끝내지 않는다', () {
    fakeAsync((async) {
      speak(async, 'one', 'en');
      speak(async, '둘', 'ko');
      expect(plugin.calls.last, 'stop');
      plugin.onCancel();
      async.flushMicrotasks();
      expect(plugin.calls.last, 'speak 둘');
      expect(results, [SpeakResult.stopped]);
      plugin.onStart();
      plugin.onComplete();
      async.flushMicrotasks();
      expect(results, [SpeakResult.stopped, SpeakResult.completed]);
    });
  });

  test('읽은 적이 없으면 멈춰도 플러그인을 만들지 않는다', () {
    fakeAsync((async) {
      service.stop();
      async.flushMicrotasks();
      expect(created, 0);
    });
  });

  test('읽기가 시작되지 않으면 제한 시간 뒤에 실패로 끝내고 기기도 멈춘다', () {
    fakeAsync((async) {
      speak(async, 'hi', 'en');
      async.elapse(const Duration(seconds: 11));
      expect(results, [SpeakResult.failed]);
      expect(plugin.calls.last, 'stop');
    });
  });

  test('읽다가 끝 알림이 끊기면 글 길이에 맞춘 시간 뒤에 끝낸다', () {
    fakeAsync((async) {
      speak(async, 'a' * 40, 'en');
      plugin.onStart();
      async.elapse(const Duration(seconds: 25));
      expect(results, isEmpty);
      async.elapse(const Duration(seconds: 10));
      expect(results, [SpeakResult.stopped]);
      expect(plugin.calls.last, 'stop');
    });
  });

  test('제때 끝난 글은 제한 시간이 지나도 다시 멈추지 않는다', () {
    fakeAsync((async) {
      speak(async, 'hi', 'en');
      plugin.onStart();
      plugin.onComplete();
      async.elapse(const Duration(minutes: 5));
      expect(results, [SpeakResult.completed]);
      expect(plugin.calls, isNot(contains('stop')));
    });
  });

  test('멈춤 제한 시간 뒤에 온 앞 글의 취소 알림이 새 글을 끝내지 않는다', () {
    fakeAsync((async) {
      speak(async, 'one', 'en');
      plugin.onStart();
      speak(async, 'two', 'en');
      async.elapse(TextToSpeechService.stopTimeout);
      expect(plugin.calls.last, 'speak two');
      plugin.onCancel();
      async.flushMicrotasks();
      expect(results, [SpeakResult.stopped]);
      plugin.onStart();
      plugin.onComplete();
      async.flushMicrotasks();
      expect(results, [SpeakResult.stopped, SpeakResult.completed]);
    });
  });

  test('준비하는 동안 이어서 눌러도 플러그인은 한 번만 만들고 마지막 글만 읽는다', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      fakeAsync((async) {
        plugin.categoryGate = Completer<void>();
        speak(async, 'one', 'en');
        speak(async, 'two', 'en');
        plugin.categoryGate!.complete();
        async.flushMicrotasks();
        expect(created, 1);
        expect(plugin.categories, 1);
        expect(plugin.calls, ['language en-US', 'speak two']);
      });
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('음성 엔진이 응답하지 않아도 읽기와 멈춤이 끝난다', () {
    fakeAsync((async) {
      plugin.hangs = true;
      speak(async, 'hi', 'en');
      async.elapse(TextToSpeechService.startTimeout);
      expect(results, [SpeakResult.failed]);

      plugin.hangs = false;
      speak(async, 'hi', 'en');
      plugin.hangs = true;
      var stopped = false;
      service.stop().then((_) => stopped = true);
      async.elapse(TextToSpeechService.stopTimeout);
      expect(stopped, isTrue);
    });
  });
}
