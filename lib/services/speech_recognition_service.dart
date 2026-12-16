import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart' show Provider;
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// 음성 인식을 준비한 결과.
enum SpeechAvailability { available, permissionDenied, unavailable }

/// 듣기 한 번에서 생기는 일.
sealed class SpeechEvent {
  const SpeechEvent();
}

/// 인식 중인 글. 확정 전이라 바뀔 수 있다.
class SpeechPartial extends SpeechEvent {
  const SpeechPartial(this.text);
  final String text;
}

/// 발화가 끝나 확정된 글(침묵으로 끝났거나 [SpeechRecognitionService.stop]을 불렀다).
class SpeechFinal extends SpeechEvent {
  const SpeechFinal(this.text);
  final String text;
}

/// 듣기가 끝났다. [SpeechFinal] 없이 오면 인식한 글이 없다.
class SpeechDone extends SpeechEvent {
  const SpeechDone();
}

/// 인식 실패. [noSpeech]면 말소리를 듣지 못했거나 알아듣지 못한 것이다.
class SpeechFailure extends SpeechEvent {
  const SpeechFailure({required this.noSpeech, required this.permissionDenied});
  final bool noSpeech;
  final bool permissionDenied;
}

/// 기기 음성 인식(Android SpeechRecognizer, iOS SFSpeechRecognizer)을 감싼다.
/// 인식한 글은 로그에 남기지 않는다. 테스트에서는 provider를 override한다.
class SpeechRecognitionService {
  SpeechRecognitionService({SpeechToText? speech})
    : _speech = speech ?? SpeechToText();

  /// 말이 이만큼 멈추면 발화가 끝난 것으로 본다(Android는 기기에 따라 무시한다).
  static const Duration pauseFor = Duration(seconds: 3);

  /// 발화 하나를 듣는 최대 시간.
  static const Duration listenFor = Duration(seconds: 60);

  /// 멈춘 뒤 최종 결과가 이만큼 오지 않으면 마지막 부분 결과를 확정한다.
  static const Duration finalTimeout = Duration(milliseconds: 1500);

  /// 앱 언어 코드 → 기기 음성 인식 locale(앞쪽 우선).
  static const Map<String, List<String>> _preferredLocales = {
    'ko': ['ko_KR', 'ko-KR'],
    'en': ['en_US', 'en-US'],
    'ja': ['ja_JP', 'ja-JP'],
    'zh': ['zh_CN', 'zh-CN', 'cmn_Hans_CN', 'cmn-Hans-CN'],
  };

  final SpeechToText _speech;

  /// 지금 듣는 중인 세션의 알림 대상. 플러그인 콜백은 초기화 때 한 번만 정해지므로 여기서 나눠 준다.
  void Function(SpeechEvent event)? _listener;
  List<LocaleName>? _locales;

  /// 듣기 번호. [listen]마다 올라간다.
  int _generation = 0;

  /// [cancel]을 부른 때의 듣기 번호.
  int _cancelledGeneration = 0;

  /// 지금 듣기의 끝 알림(done·error)을 아직 받지 않았는지.
  bool _endPending = false;

  /// 앞 듣기가 끝 알림 없이 끊긴 채 새 듣기를 시작했으면, 새 듣기가 시작(listening 상태)될 때까지
  /// 오는 끝 알림은 앞 듣기의 늦은 알림이므로 버린다.
  bool _dropStaleEnd = false;

  /// [_dropStaleEnd] 동안 버린 마지막 끝 알림. 새 듣기가 끝내 시작되지 않으면 이번 듣기의 것으로 본다.
  SpeechEvent? _droppedEnd;

  /// 새 듣기의 시작(listening 상태)을 기다리는 시간. 지나면 늦은 알림을 더 버리지 않는다.
  static const Duration staleEndWait = Duration(seconds: 2);
  Timer? _staleTimer;

  /// 권한을 묻고 음성 인식을 준비한다. 처음 부를 때 권한 창이 뜬다.
  Future<SpeechAvailability> prepare() async {
    try {
      if (await _speech.initialize(
        onStatus: _onStatus,
        onError: _onError,
        finalTimeout: finalTimeout,
      )) {
        return SpeechAvailability.available;
      }
      return await _speech.hasPermission
          ? SpeechAvailability.unavailable
          : SpeechAvailability.permissionDenied;
    } on Exception catch (error) {
      debugPrint('음성 인식 준비 실패: ${error.runtimeType}');
      return SpeechAvailability.unavailable;
    }
  }

  /// [languageCode]를 인식할 기기 locale. 기기가 지원하지 않으면 null.
  Future<String?> localeFor(String languageCode) async {
    final locales = _locales ?? await _speech.locales();
    // 일시적으로 빈 목록을 받으면 저장하지 않고 다음에 다시 묻는다.
    if (locales.isNotEmpty) _locales = locales;
    final ids = {for (final locale in locales) _normalize(locale.localeId)};
    for (final preferred in _preferredLocales[languageCode] ?? const []) {
      final id = _normalize(preferred);
      if (ids.contains(id)) {
        return locales
            .firstWhere((locale) => _normalize(locale.localeId) == id)
            .localeId;
      }
    }
    // 같은 언어의 다른 지역 locale이라도 쓴다.
    for (final locale in locales) {
      if (_normalize(locale.localeId).split('_').first == languageCode) {
        return locale.localeId;
      }
    }
    return null;
  }

  static String _normalize(String id) => id.replaceAll('-', '_');

  /// [localeId]로 발화 하나를 듣는다. 결과와 끝은 [onEvent]로 알린다.
  Future<void> listen({
    required String localeId,
    required void Function(SpeechEvent event) onEvent,
  }) async {
    final generation = ++_generation;
    _dropStaleEnd = _endPending;
    _endPending = true;
    _listener = onEvent;
    _droppedEnd = null;
    _staleTimer?.cancel();
    if (_dropStaleEnd) {
      _staleTimer = Timer(staleEndWait, () => _stopDroppingStale(generation));
    }
    await _speech.listen(
      onResult: _onResult,
      listenOptions: SpeechListenOptions(
        localeId: localeId,
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.confirmation,
        pauseFor: pauseFor,
        listenFor: listenFor,
      ),
    );
    // 플랫폼 듣기가 시작되기 전에 취소했으면 뒤늦게 켜진 마이크를 다시 끈다.
    if (_cancelledGeneration == generation && _generation == generation) {
      await _cancelPlatform();
    }
  }

  /// 새 듣기가 정해진 시간 안에 시작되지 않았다. 그 사이 버린 끝 알림은 새 듣기의 시작 실패로 보고 알린다.
  void _stopDroppingStale(int generation) {
    if (generation != _generation || !_dropStaleEnd) return;
    _dropStaleEnd = false;
    final dropped = _droppedEnd;
    _droppedEnd = null;
    if (dropped != null) _deliverEnd(dropped);
  }

  /// 발화를 확정한다. 최종 결과를 [SpeechFinal]로 받는다.
  Future<void> stop() => _speech.stop();

  /// 듣기를 취소한다. 이후 결과는 알리지 않는다.
  Future<void> cancel() {
    _listener = null;
    _cancelledGeneration = _generation;
    _staleTimer?.cancel();
    _droppedEnd = null;
    return _cancelPlatform();
  }

  /// 플랫폼 듣기를 취소한다. 취소는 정리 경로에서 불리므로 실패해도 던지지 않는다.
  Future<void> _cancelPlatform() async {
    try {
      await _speech.cancel();
    } on Exception catch (error) {
      debugPrint('음성 인식 취소 실패: ${error.runtimeType}');
    }
  }

  void _onResult(SpeechRecognitionResult result) {
    final text = result.recognizedWords.trim();
    _listener?.call(
      result.finalResult ? SpeechFinal(text) : SpeechPartial(text),
    );
  }

  void _onStatus(String status) {
    if (status == SpeechToText.listeningStatus) {
      _dropStaleEnd = false;
      _droppedEnd = null;
      _staleTimer?.cancel();
    } else if (status == SpeechToText.doneStatus) {
      _receiveEnd(const SpeechDone());
    }
  }

  void _onError(SpeechRecognitionError error) {
    final code = error.errorMsg;
    _receiveEnd(
      SpeechFailure(
        noSpeech: code == 'error_no_match' || code == 'error_speech_timeout',
        permissionDenied:
            code == 'error_permission' ||
            code == 'error_insufficient_permissions',
      ),
    );
  }

  /// 끝 알림을 받는다. 앞 듣기의 늦은 알림일 수 있는 동안에는 알리지 않고 마지막 것만 남겨 둔다.
  void _receiveEnd(SpeechEvent event) {
    if (_dropStaleEnd) {
      _droppedEnd = event;
      return;
    }
    _deliverEnd(event);
  }

  void _deliverEnd(SpeechEvent event) {
    _endPending = false;
    final listener = _listener;
    _listener = null;
    listener?.call(event);
  }
}

final speechRecognitionServiceProvider = Provider<SpeechRecognitionService>((
  ref,
) {
  final service = SpeechRecognitionService();
  ref.onDispose(() => unawaited(service.cancel()));
  return service;
});
