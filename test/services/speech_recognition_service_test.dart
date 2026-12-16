import 'dart:async';

// flutter_test가 함께 가져오는 패키지다.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:tripbler/services/speech_recognition_service.dart';

/// 플러그인 가짜. 초기화 때 받은 콜백을 테스트가 직접 부르고, [listenGate]로 listen 완료 시점을 정한다.
class _FakeSpeechToText implements SpeechToText {
  void Function(String status)? onStatus;
  void Function(SpeechRecognitionError error)? onError;
  final List<List<LocaleName>> localeAnswers = [];
  int localesCalls = 0;
  int listens = 0;
  int cancels = 0;
  Completer<void>? listenGate;

  /// null이 아니면 cancel이 이 예외를 던진다.
  Exception? cancelError;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    switch (invocation.memberName) {
      case #initialize:
        onStatus =
            invocation.namedArguments[#onStatus] as void Function(String)?;
        onError =
            invocation.namedArguments[#onError]
                as void Function(SpeechRecognitionError)?;
        return Future<bool>.value(true);
      case #locales:
        localesCalls++;
        return Future<List<LocaleName>>.value(localeAnswers.removeAt(0));
      case #listen:
        listens++;
        return listenGate?.future ?? Future<void>.value();
      case #cancel:
        cancels++;
        final error = cancelError;
        return error == null ? Future<void>.value() : Future<void>.error(error);
      case #stop:
        return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  late _FakeSpeechToText plugin;
  late SpeechRecognitionService service;

  setUp(() async {
    plugin = _FakeSpeechToText();
    service = SpeechRecognitionService(speech: plugin);
    await service.prepare();
  });

  test('locale 목록이 비어 있으면 저장하지 않고 다음에 다시 묻는다', () async {
    plugin.localeAnswers
      ..add(const [])
      ..add([LocaleName('ko_KR', '한국어')]);
    expect(await service.localeFor('ko'), isNull);
    expect(await service.localeFor('ko'), 'ko_KR');
    expect(await service.localeFor('ko'), 'ko_KR');
    expect(plugin.localesCalls, 2, reason: '비어 있지 않은 목록은 저장해 다시 묻지 않는다');
  });

  test('앞 듣기를 취소하고 곧바로 다시 들으면 앞 듣기의 늦은 끝 알림은 새 듣기를 끝내지 않는다', () async {
    final first = <SpeechEvent>[];
    final second = <SpeechEvent>[];
    await service.listen(localeId: 'ko_KR', onEvent: first.add);
    plugin.onStatus!(SpeechToText.listeningStatus);
    await service.cancel();
    await service.listen(localeId: 'ko_KR', onEvent: second.add);

    // 앞 듣기의 늦은 끝 알림(새 듣기가 시작되기 전에 도착).
    plugin.onError!(SpeechRecognitionError('error_client', true));
    plugin.onStatus!(SpeechToText.doneStatus);
    expect(second, isEmpty);
    expect(first, isEmpty, reason: '취소한 듣기에는 알리지 않는다');

    // 새 듣기가 시작된 뒤의 끝 알림은 새 듣기의 것이다.
    plugin.onStatus!(SpeechToText.listeningStatus);
    plugin.onStatus!(SpeechToText.doneStatus);
    expect(second.single, isA<SpeechDone>());
  });

  test('앞 듣기가 끝 알림을 받은 뒤 시작한 듣기는 끝 알림을 바로 받는다', () async {
    final first = <SpeechEvent>[];
    final second = <SpeechEvent>[];
    await service.listen(localeId: 'ko_KR', onEvent: first.add);
    plugin.onStatus!(SpeechToText.doneStatus);
    expect(first.single, isA<SpeechDone>());

    await service.listen(localeId: 'ko_KR', onEvent: second.add);
    plugin.onError!(SpeechRecognitionError('error_no_match', true));
    expect((second.single as SpeechFailure).noSpeech, isTrue);
  });

  test('listen이 끝나기 전에 취소하면 listen이 끝난 뒤 다시 취소해 마이크를 끈다', () async {
    plugin.listenGate = Completer<void>();
    final listening = service.listen(localeId: 'ko_KR', onEvent: (_) {});
    await service.cancel();
    expect(plugin.cancels, 1);
    plugin.listenGate!.complete();
    await listening;
    expect(plugin.cancels, 2);
  });

  test('취소 뒤 새 듣기를 시작했으면 앞 listen이 늦게 끝나도 새 듣기를 취소하지 않는다', () async {
    final gate = plugin.listenGate = Completer<void>();
    final stale = service.listen(localeId: 'ko_KR', onEvent: (_) {});
    await service.cancel();
    plugin.listenGate = null;
    await service.listen(localeId: 'en_US', onEvent: (_) {});
    gate.complete();
    await stale;
    expect(plugin.cancels, 1);
  });

  test('취소하지 않은 듣기는 listen이 끝나도 취소하지 않는다', () async {
    await service.listen(localeId: 'ko_KR', onEvent: (_) {});
    expect(plugin.cancels, 0);
  });

  test('취소하는 중 플랫폼이 예외를 던져도 밖으로 던지지 않는다', () async {
    plugin.cancelError = PlatformException(code: 'cancel');
    await service.listen(localeId: 'ko_KR', onEvent: (_) {});
    await expectLater(service.cancel(), completes);
    expect(plugin.cancels, 1);
  });

  /// 앞 듣기를 끝 알림 없이 취소한 뒤 새 듣기를 시작한다.
  List<SpeechEvent> restartAfterCancel(FakeAsync async) {
    final events = <SpeechEvent>[];
    service.listen(localeId: 'ko_KR', onEvent: (_) {});
    plugin.onStatus!(SpeechToText.listeningStatus);
    service.cancel();
    service.listen(localeId: 'en_US', onEvent: events.add);
    async.flushMicrotasks();
    return events;
  }

  test('새 듣기가 끝내 시작되지 않으면 기다리는 동안 버린 오류를 새 듣기의 실패로 알린다', () {
    fakeAsync((async) {
      final events = restartAfterCancel(async);
      plugin.onError!(SpeechRecognitionError('error_listen_failed', true));
      expect(events, isEmpty);
      async.elapse(SpeechRecognitionService.staleEndWait);
      expect(events.single, isA<SpeechFailure>());
    });
  });

  test('새 듣기가 시작되면 기다리는 동안 버린 늦은 알림은 알리지 않고 이후 알림은 바로 받는다', () {
    fakeAsync((async) {
      final events = restartAfterCancel(async);
      plugin.onStatus!(SpeechToText.doneStatus);
      plugin.onStatus!(SpeechToText.listeningStatus);
      async.elapse(SpeechRecognitionService.staleEndWait * 2);
      expect(events, isEmpty);
      plugin.onStatus!(SpeechToText.doneStatus);
      expect(events.single, isA<SpeechDone>());
    });
  });

  test('기다리는 동안 아무 알림이 없으면 시간이 지난 뒤 오는 알림을 바로 받는다', () {
    fakeAsync((async) {
      final events = restartAfterCancel(async);
      async.elapse(SpeechRecognitionService.staleEndWait);
      expect(events, isEmpty);
      plugin.onError!(SpeechRecognitionError('error_no_match', true));
      expect((events.single as SpeechFailure).noSpeech, isTrue);
    });
  });
}
