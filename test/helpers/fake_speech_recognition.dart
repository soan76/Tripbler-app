import 'package:tripbler/services/speech_recognition_service.dart';

/// 기기 음성 인식 가짜. 테스트가 [say]·[finish]·[done]·[fail]로 인식 결과를 직접 보낸다.
class FakeSpeech implements SpeechRecognitionService {
  SpeechAvailability availability = SpeechAvailability.available;

  /// 기기가 인식하지 못하는 언어.
  final Set<String> unsupported = {};

  /// null이 아니면 [localeFor]가 이 예외를 던진다(기기 locale 목록 조회 실패).
  Exception? localeError;

  /// 지금 듣는 세션의 알림 대상. 취소하면 비운다(실제 서비스와 같음).
  void Function(SpeechEvent event)? _listener;

  /// 취소된 세션도 포함한 마지막 알림 대상(늦은 결과를 흉내 낸다).
  void Function(SpeechEvent event)? lastListener;
  final List<String> localeIds = [];
  int prepares = 0;
  int stops = 0;
  int cancels = 0;

  bool get isListening => _listener != null;

  @override
  Future<SpeechAvailability> prepare() async {
    prepares++;
    return availability;
  }

  @override
  Future<String?> localeFor(String languageCode) async {
    final error = localeError;
    if (error != null) throw error;
    return unsupported.contains(languageCode) ? null : '${languageCode}_XX';
  }

  @override
  Future<void> listen({
    required String localeId,
    required void Function(SpeechEvent event) onEvent,
  }) async {
    localeIds.add(localeId);
    _listener = lastListener = onEvent;
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> cancel() async {
    cancels++;
    _listener = null;
  }

  void say(String text) => _listener?.call(SpeechPartial(text));

  void finish(String text) {
    final listener = _listener;
    listener?.call(SpeechFinal(text));
    _listener = null;
    listener?.call(const SpeechDone());
  }

  void done() {
    final listener = _listener;
    _listener = null;
    listener?.call(const SpeechDone());
  }

  void fail({bool noSpeech = false, bool permissionDenied = false}) {
    final listener = _listener;
    _listener = null;
    listener?.call(
      SpeechFailure(noSpeech: noSpeech, permissionDenied: permissionDenied),
    );
  }
}
