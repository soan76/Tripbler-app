import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../models/translation/translation_model.dart';
import '../../services/offline_photo_translation.dart'
    show OfflineTranslationException;
import '../../services/text_translation_api_service.dart';
import '../auth/auth_provider.dart';
import 'photo_translation_provider.dart';
import 'translation_home_provider.dart';
import 'translation_runner.dart';

enum TextTranslationStatus { idle, translating, completed, failed }

/// 번역 기본 화면에 입력한 글의 번역 상태.
@immutable
class TextTranslationState {
  const TextTranslationState({
    this.status = TextTranslationStatus.idle,
    this.result = '',
    this.usedModel,
    this.errorMessage,
    this.needsLanguagePack = false,
    this.onDevice = false,
  });

  final TextTranslationStatus status;

  /// 마지막으로 성공한 번역. 실패해도 지우지 않으며, 이때는 이전 결과다.
  final String result;

  /// 지금 [result]를 번역한 서버 모델. 번역을 마친 상태에서만 있다.
  final TranslationModel? usedModel;
  final String? errorMessage;

  /// 언어팩을 내려받으면 나아질 수 있는 오프라인 실패인지.
  final bool needsLanguagePack;

  /// 연결할 수 없어 기기 번역을 쓰고 있는지. 다음 번역이 끝날 때까지 이어진다.
  final bool onDevice;
}

/// 입력이 [inputDelay] 동안 멈추면 번역한다. 언어·모델이 바뀌면 바로 다시 번역한다.
/// 번역할 때마다 온라인을 먼저 쓰고, 연결할 수 없으면 기기에서 번역한다([OnlineFirst]).
class TextTranslationNotifier extends Notifier<TextTranslationState> {
  static const Duration inputDelay = Duration(milliseconds: 800);

  /// 한 번에 번역할 수 있는 글자 수. 서버 `POST /api/v1/translation`의 한도와 같다.
  static const int maxLength = 5000;

  static const String tooLongMessage = '한 번에 $maxLength자까지 번역할 수 있어요.';
  static const String _failedMessage = '잠시 후 다시 시도해 주세요.';

  String _text = '';

  /// 지금 번역 대상인 글(앞뒤 빈칸 제외). 화면이 다시 만들어질 때 입력칸을 되살린다.
  String get text => _text;

  Timer? _timer;

  /// 가장 최근 작업 번호. 늦게 끝난 이전 번역은 번호가 달라 반영하지 않는다.
  int _requestId = 0;

  /// 마지막으로 성공한 온라인 번역의 조건. 같은 조건이면 다시 요청하지 않는다.
  /// 기기 번역이었으면 비워 두어 다음에 온라인을 다시 시도한다.
  TranslationRequest? _completed;
  TranslationModel? _completedModel;

  /// 마지막으로 번역할 때 쓴 모델. null이면 서버가 정한다.
  String? _lastModelId;

  String? get _requestModelId =>
      ref.read(translationModelProvider.notifier).requestModelId;

  /// 연결할 수 없어 모델 목록을 받지 못했는지.
  bool _modelListUnreachable = false;

  @override
  TextTranslationState build() {
    ref.listen(
      photoTranslationProvider.select(
        (state) => (state.sourceLanguageCode, state.targetLanguageCode),
      ),
      (_, _) => _schedule(Duration.zero),
    );
    ref.listen(translationModelProvider, (_, _) {
      // 늦게 받은 목록으로 기본 모델이 보이게 됐을 뿐이면 요청할 모델은 그대로라 다시 번역하지 않는다.
      if (_requestModelId != _lastModelId) _schedule(Duration.zero);
    });
    // 목록을 요청하지 않고 결과만 듣는다(weak).
    ref.listen(translationModelListProvider, weak: true, (_, next) {
      if (next.isLoading) return;
      _modelListUnreachable = switch (next.error) {
        ApiException(:final isNetworkError) => isNetworkError,
        _ => false,
      };
    });
    // 로그인 세션이 바뀌면(로그인·로그아웃·계정 전환) 이전 세션의 글과 결과를 비운다.
    ref.listen(authProvider, (previous, next) {
      if (previous != null && previous.sessionId != next.sessionId) {
        setText('');
      }
    });
    ref.onDispose(() {
      _requestId++;
      _timer?.cancel();
    });
    return const TextTranslationState();
  }

  /// 입력한 글이 바뀌었다.
  void setText(String text) {
    final trimmed = text.trim();
    if (trimmed == _text) return;
    _text = trimmed;
    _schedule(inputDelay);
  }

  /// 실패한 번역을 다시 시도한다.
  void retry() => _schedule(Duration.zero);

  void _schedule(Duration delay) {
    _timer?.cancel();
    // 번역하던 작업은 조건이 바뀌었으므로 버린다.
    final requestId = ++_requestId;
    if (_text.isEmpty) {
      _completed = null;
      state = const TextTranslationState();
      return;
    }
    // 언어 교환처럼 두 값이 잇달아 바뀌어도 한 번만 번역하도록 지연이 0이어도 타이머를 쓴다.
    _timer = Timer(delay, () => unawaited(_translate(requestId)));
  }

  Future<void> _translate(int requestId) async {
    final languages = ref.read(photoTranslationProvider);
    final request = TranslationRequest(
      text: _text,
      source: languages.sourceLanguageCode,
      target: languages.targetLanguageCode,
      modelId: _requestModelId,
    );
    _lastModelId = request.modelId;
    if (request == _completed) {
      // 바꿨다가 되돌린 경우: 이미 가진 결과를 그대로 쓴다.
      state = TextTranslationState(
        status: TextTranslationStatus.completed,
        result: state.result,
        usedModel: _completedModel,
      );
      return;
    }
    if (request.text.length > maxLength) {
      _fail(tooLongMessage);
      return;
    }

    state = TextTranslationState(
      status: TextTranslationStatus.translating,
      result: state.result,
      onDevice: state.onDevice,
    );
    try {
      final (result, :onDevice) = await ref
          .read(translationRunnerProvider)
          .run(
            request,
            isNeeded: () => _isCurrent(requestId),
            onDeviceStart: () => state = TextTranslationState(
              status: TextTranslationStatus.translating,
              result: state.result,
              onDevice: true,
            ),
          );
      if (!_isCurrent(requestId)) return;
      _completed = onDevice ? null : request;
      _completedModel = result.usedModel;
      state = TextTranslationState(
        status: TextTranslationStatus.completed,
        result: result.text,
        usedModel: result.usedModel,
        onDevice: onDevice,
      );
      if (_modelListUnreachable && !onDevice) {
        // 이제 연결됐으므로 못 받은 모델 목록을 다시 받는다.
        _modelListUnreachable = false;
        ref.invalidate(translationModelListProvider);
      }
    } catch (error) {
      debugPrint('글 번역 실패: ${error.runtimeType}');
      if (!_isCurrent(requestId)) return;
      if (request.modelId != null &&
          error is ApiException &&
          error.code == TextTranslationApiService.modelNotAvailableCode) {
        // 고른 모델이 서버에서 사라졌다. 목록을 다시 받으면 기본값으로 돌아가 다시 번역한다.
        ref.invalidate(translationModelListProvider);
      }
      _fail(
        switch (error) {
          ApiException(:final message) => message,
          _ => _failedMessage,
        },
        needsLanguagePack:
            error is OfflineTranslationException && error.needsLanguagePack,
      );
    }
  }

  bool _isCurrent(int requestId) => ref.mounted && requestId == _requestId;

  void _fail(String message, {bool needsLanguagePack = false}) {
    state = TextTranslationState(
      status: TextTranslationStatus.failed,
      result: state.result,
      errorMessage: message,
      needsLanguagePack: needsLanguagePack,
    );
  }
}

final textTranslationProvider =
    NotifierProvider<TextTranslationNotifier, TextTranslationState>(
      TextTranslationNotifier.new,
    );
