import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/connection_failure.dart';
import '../../models/translation/translation_model.dart';
import '../../repositories/auth/auth_exceptions.dart';
import '../auth/auth_provider.dart';
import 'photo_translation_dependencies.dart'
    show offlinePhotoTranslationProvider;
import 'translation_home_provider.dart';

/// 글 번역 한 건의 조건.
@immutable
class TranslationRequest {
  const TranslationRequest({
    required this.text,
    required this.source,
    required this.target,
    required this.modelId,
  });

  final String text;
  final String source;
  final String target;

  /// null이면 서버가 번역 방법을 정한다.
  final String? modelId;

  @override
  bool operator ==(Object other) =>
      other is TranslationRequest &&
      other.text == text &&
      other.source == source &&
      other.target == target &&
      other.modelId == modelId;

  @override
  int get hashCode => Object.hash(text, source, target, modelId);
}

/// 글 번역 한 건을 실행한다. 어떤 요청을 쓰고 버릴지(최신 요청만, 카드별 독립 등)는 부르는 쪽이 정한다.
///
/// 온라인을 먼저 쓰고 연결할 수 없으면 기기에서 번역한다([OnlineFirst]). 기기 번역은 앱 전체에서
/// 한 번에 하나만 되므로 글·음성 번역이 같은 순서 큐를 쓴다.
class TranslationRunner {
  TranslationRunner(this._ref);

  final Ref _ref;

  /// 기기 번역은 한 번에 하나만 되므로 앞 번역이 끝난 뒤 시작한다.
  Future<void> _offlineQueue = Future.value();

  /// [request]를 번역한다. [isNeeded]가 false가 되면 연결 확인·기기 번역을 시작하지 않으며,
  /// 이때 돌려준 결과는 부르는 쪽이 버린다. [onDeviceStart]는 기기 번역을 실제로 시작할 때 부른다.
  Future<(TextTranslationResult, {bool onDevice})> run(
    TranslationRequest request, {
    required bool Function() isNeeded,
    void Function()? onDeviceStart,
  }) async {
    if (request.source == request.target) {
      return (TextTranslationResult(text: request.text), onDevice: false);
    }
    return _ref
        .read(onlineFirstProvider)
        .run(
          online: () async => (await _runOnServer(request), onDevice: false),
          device: () async => (
            TextTranslationResult(
              text: await _runOnDevice(request, isNeeded, onDeviceStart),
            ),
            onDevice: true,
          ),
          isNeeded: isNeeded,
        );
  }

  Future<TextTranslationResult> _runOnServer(TranslationRequest request) async {
    final api = _ref.read(textTranslationApiServiceProvider);
    Future<TextTranslationResult> send(String? authorizationHeader) =>
        api.translate(
          text: request.text,
          sourceLanguageCode: request.source,
          targetLanguageCode: request.target,
          modelId: request.modelId,
          authorizationHeader: authorizationHeader,
        );
    // 로그인하지 않아도 모델을 고르지 않으면 번역할 수 있다(서버가 Google 번역을 쓴다).
    if (!_ref.read(authProvider).isAuthenticated) return send(null);

    Object? translationError;
    try {
      return await _ref.read(authorizedRequestRunnerProvider)((header) async {
        try {
          return await send(header);
        } on ApiException catch (error) {
          if (error.statusCode != 401) translationError = error;
          rethrow;
        }
      });
    } catch (error) {
      // 번역이 아니라 인증(토큰 읽기·재발급)이 실패했고 정해진 모델이 없으면 로그인 없이 한 번 더 요청한다.
      // 세션이 끝났거나 바뀐 경우는 입력한 글도 비우므로 다시 보내지 않는다.
      final canRetry =
          request.modelId == null &&
          !identical(error, translationError) &&
          error is! SessionExpiredException &&
          error is! SessionChangedException &&
          !(error is ApiException &&
              error.connectionFailure == ConnectionFailure.unreachable);
      if (!canRetry) rethrow;
      return send(null);
    }
  }

  Future<String> _runOnDevice(
    TranslationRequest request,
    bool Function() isNeeded,
    void Function()? onStart,
  ) async {
    if (!isNeeded()) return '';
    final service = _ref.read(offlinePhotoTranslationProvider);
    final previous = _offlineQueue;
    final done = Completer<void>();
    _offlineQueue = done.future;
    try {
      await previous;
      // 기다리는 사이 쓰지 않게 됐으면 번역하지 않는다(결과는 호출부가 버린다).
      if (!isNeeded()) return '';
      return await service.translateText(
        request.text,
        request.source,
        request.target,
        onStart: () {
          if (isNeeded()) onStart?.call();
        },
      );
    } finally {
      done.complete();
    }
  }
}

final translationRunnerProvider = Provider<TranslationRunner>(
  TranslationRunner.new,
);
