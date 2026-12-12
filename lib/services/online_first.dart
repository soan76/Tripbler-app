import 'dart:async';

import '../core/network/api_exception.dart';
import '../core/network/connection_failure.dart';

/// 온라인 번역을 먼저 하고, 인터넷에 연결할 수 없을 때만 기기 번역으로 바꾼다
/// (설계 docs/mockups/translation-home.md "오프라인 자동 전환").
class OnlineFirst {
  const OnlineFirst({required this.isReachable});

  /// 응답이 이만큼 없으면 연결을 확인한다.
  static const Duration responseWait = Duration(seconds: 10);

  /// 서버에 닿는지 짧게 확인한다.
  final Future<bool> Function() isReachable;

  /// [online]을 실행한다. 연결할 수 없으면 결과를 버리고 [device]를 실행한다.
  /// 인증·서버 오류처럼 연결과 상관없는 실패는 그대로 던진다.
  ///
  /// [isNeeded]가 false면(글이 바뀌는 등 결과를 쓰지 않게 되면) 연결을 확인하거나 바꾸지 않는다.
  Future<T> run<T>({
    required Future<T> Function() online,
    required Future<T> Function() device,
    bool Function() isNeeded = _always,
  }) async {
    // 응답을 기다리다 확인하는 중에 요청이 실패하면 같은 확인 결과를 쓴다.
    Future<bool>? checking;
    Future<bool> check() =>
        checking ??= isReachable().whenComplete(() => checking = null);

    var confirmed = false;
    final lost = Completer<T>();
    final timer = Timer(responseWait, () async {
      if (!isNeeded()) return;
      confirmed = await check();
      if (!confirmed && !lost.isCompleted) {
        lost.completeError(const _ConnectionLost());
      }
    });
    try {
      // 먼저 끝난 쪽만 쓴다. 버린 요청의 늦은 결과와 오류는 무시된다.
      return await Future.any([online(), lost.future]);
    } on _ConnectionLost {
      if (!isNeeded()) rethrow;
      return device();
    } on ApiException catch (error) {
      final bool connected;
      switch (error.connectionFailure) {
        case ConnectionFailure.unreachable:
          connected = false;
        case ConnectionFailure.interrupted when isNeeded():
          connected = await check();
        case ConnectionFailure.timedOut when isNeeded():
          // 기다리는 동안 이미 확인했으면 서버가 느린 것이다.
          connected = confirmed || await check();
        default:
          connected = true;
      }
      if (connected || !isNeeded()) rethrow;
      return device();
    } finally {
      timer.cancel();
    }
  }

  static bool _always() => true;
}

class _ConnectionLost implements Exception {
  const _ConnectionLost();
}
