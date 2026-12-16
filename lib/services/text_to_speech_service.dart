import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;
import 'package:flutter_tts/flutter_tts.dart';

/// 글 읽기 한 번이 끝난 이유.
enum SpeakResult { completed, stopped, languageUnavailable, failed }

/// 기기 음성 합성(Android TextToSpeech, iOS AVSpeechSynthesizer)을 감싼다. 한 번에 하나만 읽는다.
/// 읽는 글은 로그에 남기지 않는다. 테스트에서는 provider를 override한다.
class TextToSpeechService {
  TextToSpeechService({FlutterTts Function()? createTts})
    : _createTts = createTts ?? FlutterTts.new;

  /// 멈춘 뒤 기기의 끝 알림을 기다리는 최대 시간.
  static const Duration stopTimeout = Duration(milliseconds: 500);

  /// 기기에 맡긴 뒤 읽기 시작 알림을 기다리는 최대 시간. 넘으면 실패로 본다(음성 엔진이 응답하지 않음).
  static const Duration startTimeout = Duration(seconds: 10);

  /// 읽기가 시작된 뒤 끝 알림을 기다리는 최대 시간. 느린 말 속도에서도 끊기지 않게 넉넉히 둔다.
  static Duration _speakLimit(String text) =>
      Duration(seconds: 10, milliseconds: 500 * text.length);

  /// 앱 언어 코드 → 기기 음성 언어 태그.
  static const Map<String, String> _languageTags = {
    'ko': 'ko-KR',
    'en': 'en-US',
    'ja': 'ja-JP',
    'zh': 'zh-CN',
  };

  final FlutterTts Function() _createTts;

  /// 처음 읽을 때 한 번만 만든다.
  Future<FlutterTts>? _tts;

  /// 지금 읽는 글의 결과.
  Completer<SpeakResult>? _current;

  /// 기기에 읽기를 맡긴 뒤 끝 알림(완료·취소·오류)을 받으면 끝난다. 맡긴 글이 없으면 null.
  Completer<void>? _platformEnd;

  /// 기기에 맡긴 글의 결과. 이어서 다른 글을 읽으면 [_current]와 다를 수 있다.
  Completer<SpeakResult>? _platformResult;

  /// 기기에 맡긴 글의 읽기 시작 알림을 받았는지.
  bool _started = false;

  /// 시작·끝 알림이 오지 않을 때를 대비한 타이머.
  Timer? _watchdog;

  /// [text]를 [languageCode] 발음으로 읽고, 읽기가 끝나면 이유를 돌려준다. 읽던 글은 멈춘다.
  Future<SpeakResult> speak(String text, String languageCode) async {
    final previous = _current;
    final current = _current = Completer<SpeakResult>();
    if (previous != null && !previous.isCompleted) {
      previous.complete(SpeakResult.stopped);
    }
    unawaited(_start(current, text, languageCode));
    return current.future;
  }

  Future<void> _start(
    Completer<SpeakResult> current,
    String text,
    String languageCode,
  ) async {
    try {
      final tts = await (_tts ??= _create());
      // 앞 글의 늦은 끝 알림이 새 글의 것으로 섞이지 않게 먼저 끝낸다.
      await _stopPlatform();
      if (current.isCompleted) return;
      // 음성 엔진이 응답하지 않으면 플러그인 호출 자체가 끝나지 않는다.
      final supported = await tts
          .setLanguage(_languageTags[languageCode] ?? languageCode)
          .timeout(startTimeout);
      if (current.isCompleted) return;
      if (supported != 1) {
        current.complete(SpeakResult.languageUnavailable);
        return;
      }
      _platformEnd = Completer<void>();
      _platformResult = current;
      _started = false;
      _watch(startTimeout, SpeakResult.failed);
      tts.setStartHandler(() {
        if (_platformEnd == null) return;
        _started = true;
        _watch(_speakLimit(text), SpeakResult.stopped);
      });
      await tts.speak(text, focus: true);
    } on Exception catch (error) {
      debugPrint('발음 재생 실패: ${error.runtimeType}');
      if (identical(_platformResult, current)) _endPlatform();
      if (!current.isCompleted) current.complete(SpeakResult.failed);
    }
  }

  /// [limit] 안에 다음 알림이 오지 않으면 [result]로 끝내고 기기도 멈춘다.
  void _watch(Duration limit, SpeakResult result) {
    _watchdog?.cancel();
    _watchdog = Timer(limit, () {
      final current = _platformResult;
      if (current != null && !current.isCompleted) current.complete(result);
      unawaited(_stopPlatform());
    });
  }

  Future<FlutterTts> _create() async {
    final tts = _createTts()
      ..setCompletionHandler(() => _finish(SpeakResult.completed))
      ..setCancelHandler(() => _finish(SpeakResult.stopped))
      ..setErrorHandler((_) => _finish(SpeakResult.failed));
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // 무음 스위치가 켜져 있어도 들리게 하고, 다른 앱 소리는 읽는 동안만 줄인다.
      try {
        await tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [
          IosTextToSpeechAudioCategoryOptions.duckOthers,
        ]);
      } on Exception {
        // 실패를 저장해 두지 않고 다음에 읽을 때 다시 준비한다.
        _tts = null;
        rethrow;
      }
    }
    return tts;
  }

  /// 읽기를 멈춘다. 기기 소리가 멎은 뒤 끝나므로, 이어서 마이크를 켜도 소리가 섞이지 않는다.
  Future<void> stop() async {
    final current = _current;
    if (current != null && !current.isCompleted) {
      current.complete(SpeakResult.stopped);
    }
    await _stopPlatform();
  }

  /// 정리 경로에서도 불리므로 실패해도 던지지 않는다.
  Future<void> _stopPlatform() async {
    final end = _platformEnd;
    final creating = _tts;
    if (end == null || creating == null) return;
    _watchdog?.cancel();
    try {
      final tts = await creating;
      await tts.stop().timeout(stopTimeout);
      await end.future.timeout(stopTimeout, onTimeout: () {});
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // 플러그인은 취소했을 때 줄여 둔 다른 앱 소리를 되돌리지 않는다.
        await tts.setSharedInstance(false);
      }
    } on Exception catch (error) {
      debugPrint('발음 멈춤 실패: ${error.runtimeType}');
    }
    if (identical(_platformEnd, end)) _endPlatform();
  }

  void _finish(SpeakResult result) {
    // 맡긴 글이 없을 때 온 알림은 이미 정리한 글의 늦은 알림이다.
    if (_platformEnd == null) return;
    final current = _platformResult;
    // 새 글이 시작되기 전에 온 완료·취소는 앞 글의 늦은 알림이다. 오류는 시작 전에도 날 수 있어 받는다.
    if (!_started &&
        result != SpeakResult.failed &&
        current != null &&
        !current.isCompleted) {
      return;
    }
    _endPlatform();
    if (current != null && !current.isCompleted) current.complete(result);
  }

  void _endPlatform() {
    final end = _platformEnd;
    _platformEnd = null;
    _platformResult = null;
    _watchdog?.cancel();
    if (end != null && !end.isCompleted) end.complete();
  }
}

final textToSpeechServiceProvider = Provider<TextToSpeechService>((ref) {
  final service = TextToSpeechService();
  ref.onDispose(() => unawaited(service.stop()));
  return service;
});
