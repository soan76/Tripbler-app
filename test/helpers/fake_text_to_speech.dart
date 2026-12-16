import 'dart:async';

import 'package:tripbler/services/text_to_speech_service.dart';

/// 기기 음성 합성 가짜. 테스트가 [end]로 읽기를 끝낸다.
class FakeTts implements TextToSpeechService {
  final List<(String text, String languageCode)> spoken = [];
  int stops = 0;
  Completer<SpeakResult>? _current;

  /// null이 아니면 [stop]이 이 작업이 끝날 때까지 기다린다(기기 소리가 늦게 멎음).
  Completer<void>? stopGate;

  bool get isSpeaking => _current != null;

  @override
  Future<SpeakResult> speak(String text, String languageCode) {
    end(SpeakResult.stopped);
    spoken.add((text, languageCode));
    return (_current = Completer<SpeakResult>()).future;
  }

  @override
  Future<void> stop() async {
    stops++;
    end(SpeakResult.stopped);
    await stopGate?.future;
  }

  void end(SpeakResult result) {
    final current = _current;
    _current = null;
    current?.complete(result);
  }
}
