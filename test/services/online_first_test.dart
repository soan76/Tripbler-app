import 'dart:async';

// flutter_test가 함께 가져오는 패키지다.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/core/network/api_exception.dart';
import 'package:tripbler/core/network/connection_failure.dart';
import 'package:tripbler/services/online_first.dart';

void main() {
  const error = ApiException(message: 'x');
  ApiException failure(ConnectionFailure kind) =>
      ApiException(message: 'x', connectionFailure: kind);

  /// 온라인 요청을 [online]으로 조절하며 실행한다. 끝난 값이나 오류는 [outcome]에 담는다.
  void run(
    void Function(
      FakeAsync async,
      Completer<String> online,
      List<Completer<bool>> checks,
      Object? Function() outcome,
    )
    body, {
    bool needed = true,
  }) {
    fakeAsync((async) {
      final online = Completer<String>();
      final checks = <Completer<bool>>[];
      Object? outcome;
      unawaited(
        OnlineFirst(
              isReachable: () {
                checks.add(Completer());
                return checks.last.future;
              },
            )
            .run(
              online: () => online.future,
              device: () async => '기기',
              isNeeded: () => needed,
            )
            .then<void>(
              (value) => outcome = value,
              onError: (Object e) => outcome = e,
            ),
      );
      body(async, online, checks, () {
        async.flushMicrotasks();
        return outcome;
      });
      expect(async.pendingTimers, isEmpty);
    });
  }

  test('10초 안에 답하면 연결을 확인하지 않는다', () {
    run((async, online, checks, outcome) {
      async.elapse(const Duration(seconds: 9));
      online.complete('온라인');
      expect(outcome(), '온라인');
      expect(checks, isEmpty);
    });
  });

  test('10초 동안 답이 없고 연결도 안 되면 기기 번역으로 바꾸고 늦은 결과와 오류를 버린다', () {
    for (final late in [true, false]) {
      run((async, online, checks, outcome) {
        async.elapse(const Duration(seconds: 10));
        expect(outcome(), isNull);
        checks.single.complete(false);
        expect(outcome(), '기기');
        late ? online.complete('늦음') : online.completeError(error);
        expect(outcome(), '기기');
      });
    }
  });

  test('연결이 확인되면 원래 요청을 계속 기다리고, 시간 초과는 오류로 남긴다', () {
    run((async, online, checks, outcome) {
      async.elapse(const Duration(seconds: 10));
      checks.single.complete(true);
      async.elapse(const Duration(seconds: 60));
      online.completeError(failure(ConnectionFailure.timedOut));
      expect(outcome(), isA<ApiException>());
      expect(checks, hasLength(1));
    });
  });

  test('확인하는 중에 요청이 끝나면 그 결과를 쓴다', () {
    run((async, online, checks, outcome) {
      async.elapse(const Duration(seconds: 11));
      online.complete('온라인');
      expect(outcome(), '온라인');
      checks.single.complete(false);
      expect(outcome(), '온라인');
    });
  });

  test('응답 대기 중 끊기면 연결을 확인해 오류와 기기 번역을 가른다', () {
    for (final reachable in [true, false]) {
      run((async, online, checks, outcome) {
        online.completeError(failure(ConnectionFailure.interrupted));
        async.flushMicrotasks();
        checks.single.complete(reachable);
        expect(outcome(), reachable ? isA<ApiException>() : '기기');
      });
    }
  });

  test('확인하는 중에 끊기면 같은 확인 결과를 쓴다', () {
    run((async, online, checks, outcome) {
      async.elapse(const Duration(seconds: 10));
      online.completeError(failure(ConnectionFailure.interrupted));
      async.flushMicrotasks();
      expect(checks, hasLength(1));
      checks.single.complete(false);
      expect(outcome(), '기기');
    });
  });

  test('연결할 수 없으면 확인하지 않고 바로 기기 번역으로 바꾼다', () {
    run((async, online, checks, outcome) {
      online.completeError(failure(ConnectionFailure.unreachable));
      expect(outcome(), '기기');
      expect(checks, isEmpty);
    });
  });

  test('연결 거부와 연결과 상관없는 오류는 그대로 던진다', () {
    for (final e in [error, failure(ConnectionFailure.rejected)]) {
      run((async, online, checks, outcome) {
        online.completeError(e);
        expect(outcome(), e);
        expect(checks, isEmpty);
      });
    }
  });

  test('결과가 필요 없어졌으면 연결을 확인하지 않는다', () {
    run(needed: false, (async, online, checks, outcome) {
      async.elapse(const Duration(seconds: 10));
      expect(checks, isEmpty);
      online.completeError(failure(ConnectionFailure.interrupted));
      expect(outcome(), isA<ApiException>());
      expect(checks, isEmpty);
    });
  });
}
