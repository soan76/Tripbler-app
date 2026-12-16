import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../services/offline_photo_translation.dart'
    show OfflineTranslationException;
import '../../services/speech_recognition_service.dart';
import '../../services/text_to_speech_service.dart';
import '../../services/text_translation_api_service.dart';
import '../auth/auth_provider.dart';
import 'photo_translation_provider.dart';
import 'text_translation_provider.dart' show TextTranslationNotifier;
import 'translation_home_provider.dart';
import 'translation_runner.dart';
import 'voice_translation_state.dart';

export 'voice_translation_state.dart';

/// 대화형 음성 번역(설계 docs/voice-translation.md).
///
/// 마이크를 한 번 누르면 발화 하나를 듣고, 말이 멈추거나 마이크를 다시 누르면 확정해 번역한다.
/// 확정하면 번역을 기다리지 않고 다음 차례(반대 언어)로 바꾼다. 카드마다 요청이 독립이며,
/// 화면 이탈·탭 이동·백그라운드에서는 확정 전 발화를 버리고 서버로 보내지 않는다.
class VoiceTranslationNotifier extends Notifier<VoiceTranslationState> {
  static const String noSpeechMessage = '잘 듣지 못했어요. 다시 말해 주세요.';
  static const String recognitionFailedMessage = '음성을 인식하지 못했어요. 다시 시도해 주세요.';
  static const String rateLimitMessage =
      '번역 요청 한도를 넘었어요. 잠시 후 다시 시도하거나 글 번역 화면에서 다른 모델을 골라 주세요.';
  static const String _failedMessage = '잠시 후 다시 시도해 주세요.';

  /// 마이크를 다시 눌러 확정한 뒤 최종 결과나 끝 알림을 기다리는 최대 시간.
  /// 플러그인의 finalTimeout(1.5초)보다 길게 두고, 넘으면 확정하지 않고 끝낸다.
  static const Duration stopTimeout = Duration(seconds: 4);

  /// 메모리에 두는 카드 수 상한. 넘으면 가장 오래된 끝난(완료·실패) 카드부터 지운다.
  static const int maxCards = 100;

  /// 로그인 세션·정리 번호. 바뀌면 이전 세션의 듣기와 번역 응답을 모두 버린다.
  int _session = 0;

  /// 듣기 번호. 시작·확정·취소마다 올라가며, 지난 듣기의 늦은 인식 결과를 버린다.
  int _listenId = 0;

  int _nextCardId = 0;
  int _noticeId = 0;

  /// 지금 듣는 발화의 카드. 첫 부분 결과가 오기 전에는 null이다.
  int? _activeCardId;

  /// 확정(`stopping`)에서 벗어나지 못할 때를 대비한 타이머.
  Timer? _stopTimer;

  SpeechRecognitionService get _speech =>
      ref.read(speechRecognitionServiceProvider);

  @override
  VoiceTranslationState build() {
    // 로그인 세션이 바뀌면(로그인·로그아웃·계정 전환) 이전 세션의 대화를 비운다.
    ref.listen(authProvider, (previous, next) {
      if (previous != null && previous.sessionId != next.sessionId) {
        _session++;
        _abortListening();
        state = const VoiceTranslationState();
      }
    });
    // 듣는 중에 언어가 바뀌면 확정하지 않고 버린다. 새 언어는 다음 발화부터 쓴다.
    ref.listen(
      photoTranslationProvider.select(
        (state) => (state.sourceLanguageCode, state.targetLanguageCode),
      ),
      (_, _) {
        cancelListening();
        if (state.issue == VoiceIssue.localeUnavailable) {
          state = state.copyWith(clearIssue: true);
        }
      },
    );
    // 정리 중에는 ref를 쓸 수 없으므로 미리 받아 둔다.
    final speech = _speech;
    ref.onDispose(() {
      _session++;
      _listenId++;
      _stopTimer?.cancel();
      unawaited(speech.cancel());
    });
    return const VoiceTranslationState();
  }

  /// 지금 말할 언어와 번역할 언어. 원문이 자동 감지이거나 두 언어가 같으면 null이다.
  (String, String)? get _direction {
    final languages = ref.read(photoTranslationProvider);
    final source = languages.sourceLanguageCode;
    final target = languages.targetLanguageCode;
    if (source == 'auto' || source == target) return null;
    return state.speakingSource ? (source, target) : (target, source);
  }

  /// 마이크: 듣지 않으면 시작하고, 듣는 중이면 확정한다. 준비·확정 중에는 무시한다.
  void toggle() {
    switch (state.listen) {
      case VoiceListenStatus.idle:
        unawaited(_start());
      case VoiceListenStatus.listening:
        unawaited(_confirm());
      case VoiceListenStatus.preparing || VoiceListenStatus.stopping:
        break;
    }
  }

  /// 말할 차례(원문 언어 ↔ 번역 언어)를 바꾼다. 듣는 중에는 바꾸지 않는다.
  void switchSpeaker() {
    if (state.listen != VoiceListenStatus.idle) return;
    state = state.copyWith(
      speakingSource: !state.speakingSource,
      clearIssue: state.issue == VoiceIssue.localeUnavailable,
    );
  }

  /// 확정 전 발화를 버린다(화면 이탈·탭 이동·백그라운드). 서버로 보내지 않는다.
  void cancelListening() {
    // 화면보다 provider가 먼저 정리되면(앱 종료) 정리 때 이미 듣기를 취소했다.
    if (!ref.mounted || state.listen == VoiceListenStatus.idle) return;
    _abortListening();
    state = state.copyWith(
      listen: VoiceListenStatus.idle,
      cards: _withoutActive(),
    );
  }

  /// 실패한 카드를 다시 번역한다. 카드의 언어·모델을 그대로 쓰되, 모델이 사라졌으면 지금 고른 모델을 쓴다.
  void retry(int cardId) {
    final card = _card(cardId);
    if (card == null || card.status != VoiceCardStatus.failed) return;
    final next = VoiceCard(
      id: card.id,
      sourceCode: card.sourceCode,
      targetCode: card.targetCode,
      original: card.original,
      incoming: card.incoming,
      modelId: card.modelUnavailable
          ? ref.read(translationModelProvider.notifier).requestModelId
          : card.modelId,
      translated: card.translated,
      status: VoiceCardStatus.translating,
      attempt: card.attempt + 1,
    );
    _replace(next);
    unawaited(_translate(next));
  }

  Future<void> _start() async {
    final direction = _direction;
    if (direction == null) return;
    final (from, to) = direction;
    final listenId = ++_listenId;
    _activeCardId = null;
    _stopTimer?.cancel();
    state = state.copyWith(
      listen: VoiceListenStatus.preparing,
      clearIssue: true,
    );

    // 번역문을 읽는 소리를 마이크가 듣지 않게 먼저 멈춘다.
    await ref.read(textToSpeechServiceProvider).stop();
    if (!_isListen(listenId)) return;
    final availability = await _speech.prepare();
    if (!_isListen(listenId)) return;
    if (availability != SpeechAvailability.available) {
      state = state.copyWith(
        listen: VoiceListenStatus.idle,
        issue: availability == SpeechAvailability.permissionDenied
            ? VoiceIssue.permissionDenied
            : VoiceIssue.unavailable,
      );
      return;
    }
    final String? localeId;
    try {
      localeId = await _speech.localeFor(from);
    } on Exception catch (error) {
      debugPrint('음성 인식 언어 확인 실패: ${error.runtimeType}');
      if (!_isListen(listenId)) return;
      state = state.copyWith(
        listen: VoiceListenStatus.idle,
        issue: VoiceIssue.unavailable,
      );
      return;
    }
    if (!_isListen(listenId)) return;
    if (localeId == null) {
      state = state.copyWith(
        listen: VoiceListenStatus.idle,
        issue: VoiceIssue.localeUnavailable,
        issueLanguageCode: from,
      );
      return;
    }

    state = state.copyWith(listen: VoiceListenStatus.listening);
    try {
      await _speech.listen(
        localeId: localeId,
        onEvent: (event) => _onEvent(listenId, event, from, to),
      );
    } on Exception catch (error) {
      debugPrint('음성 인식 시작 실패: ${error.runtimeType}');
      if (!_isListen(listenId)) return;
      _listenId++;
      state = state.copyWith(
        listen: VoiceListenStatus.idle,
        cards: _withoutActive(),
        notice: _notice(recognitionFailedMessage),
      );
    }
  }

  /// 마이크를 다시 눌러 확정한다. 최종 결과가 오면 번역한다.
  Future<void> _confirm() async {
    final listenId = _listenId;
    state = state.copyWith(listen: VoiceListenStatus.stopping);
    _stopTimer?.cancel();
    _stopTimer = Timer(stopTimeout, () {
      if (!_isListen(listenId)) return;
      // 최종 결과도 끝 알림도 오지 않았다. 확정하지 않고 끝낸다.
      unawaited(_speech.cancel());
      _end(_notice(noSpeechMessage));
    });
    try {
      await _speech.stop();
    } on Exception catch (error) {
      debugPrint('음성 인식 멈춤 실패: ${error.runtimeType}');
      if (_isListen(listenId)) cancelListening();
    }
  }

  bool _isListen(int listenId) =>
      ref.mounted &&
      listenId == _listenId &&
      state.listen != VoiceListenStatus.idle;

  void _onEvent(int listenId, SpeechEvent event, String from, String to) {
    if (!_isListen(listenId)) return;
    switch (event) {
      case SpeechPartial(:final text):
        if (text.isEmpty) return;
        _showPartial(text, from, to);
      case SpeechFinal(:final text):
        _finish(text, from, to);
      case SpeechDone():
        // 최종 결과 없이 끝났으면 알아들은 글이 없다.
        _end(_notice(noSpeechMessage));
      case SpeechFailure(:final noSpeech, :final permissionDenied):
        if (permissionDenied) {
          _end(null);
          state = state.copyWith(issue: VoiceIssue.permissionDenied);
        } else {
          _end(_notice(noSpeech ? noSpeechMessage : recognitionFailedMessage));
        }
    }
  }

  void _showPartial(String text, String from, String to) {
    final active = _activeCardId == null ? null : _card(_activeCardId!);
    if (active != null) {
      _replace(active.copyWith(original: text));
      return;
    }
    final card = VoiceCard(
      id: _nextCardId++,
      sourceCode: from,
      targetCode: to,
      original: text,
      incoming: !state.speakingSource,
    );
    _activeCardId = card.id;
    state = state.copyWith(
      cards: cappedVoiceCards([...state.cards, card], maxCards),
    );
  }

  /// 발화를 확정한다: 카드를 번역 중으로 바꾸고, 다음 차례로 넘긴 뒤 번역을 시작한다.
  void _finish(String text, String from, String to) {
    if (text.isEmpty) {
      _end(_notice(noSpeechMessage));
      return;
    }
    _listenId++;
    _stopTimer?.cancel();
    final active = _activeCardId == null ? null : _card(_activeCardId!);
    _activeCardId = null;
    final card = VoiceCard(
      id: active?.id ?? _nextCardId++,
      sourceCode: from,
      targetCode: to,
      original: text,
      incoming: !state.speakingSource,
      modelId: ref.read(translationModelProvider.notifier).requestModelId,
      status: VoiceCardStatus.translating,
    );
    state = state.copyWith(
      cards: active == null
          ? cappedVoiceCards([...state.cards, card], maxCards)
          : [for (final c in state.cards) c.id == card.id ? card : c],
      listen: VoiceListenStatus.idle,
      speakingSource: !state.speakingSource,
    );
    unawaited(_translate(card));
  }

  /// 확정 없이 듣기를 끝낸다. 듣던 카드는 지운다.
  void _end(VoiceNotice? notice) {
    _listenId++;
    _stopTimer?.cancel();
    state = state.copyWith(
      listen: VoiceListenStatus.idle,
      cards: _withoutActive(),
      notice: notice,
    );
  }

  void _abortListening() {
    _listenId++;
    _stopTimer?.cancel();
    unawaited(_speech.cancel());
  }

  /// 듣던(확정 전) 카드를 뺀 목록.
  List<VoiceCard> _withoutActive() {
    final activeId = _activeCardId;
    _activeCardId = null;
    if (activeId == null) return state.cards;
    return [
      for (final card in state.cards)
        if (card.id != activeId) card,
    ];
  }

  VoiceNotice _notice(String message) => VoiceNotice(++_noticeId, message);

  VoiceCard? _card(int id) {
    for (final card in state.cards) {
      if (card.id == id) return card;
    }
    return null;
  }

  void _replace(VoiceCard card) {
    state = state.copyWith(
      cards: [for (final c in state.cards) c.id == card.id ? card : c],
    );
  }

  Future<void> _translate(VoiceCard card) async {
    final session = _session;
    bool isNeeded() =>
        ref.mounted &&
        session == _session &&
        _card(card.id)?.attempt == card.attempt;

    if (card.original.length > TextTranslationNotifier.maxLength) {
      _fail(card, TextTranslationNotifier.tooLongMessage);
      return;
    }
    try {
      final (result, :onDevice) = await ref
          .read(translationRunnerProvider)
          .run(
            TranslationRequest(
              text: card.original,
              source: card.sourceCode,
              target: card.targetCode,
              modelId: card.modelId,
            ),
            isNeeded: isNeeded,
          );
      if (!isNeeded()) return;
      _replace(
        _card(card.id)!.copyWith(
          status: VoiceCardStatus.completed,
          translated: result.text,
          usedModel: result.usedModel,
          onDevice: onDevice,
          clearError: true,
        ),
      );
    } catch (error) {
      debugPrint('음성 번역 실패: ${error.runtimeType}');
      if (!isNeeded()) return;
      final modelUnavailable =
          card.modelId != null &&
          error is ApiException &&
          error.code == TextTranslationApiService.modelNotAvailableCode;
      if (modelUnavailable) {
        // 고른 모델이 서버에서 사라졌다. 목록을 다시 받으면 기본값으로 돌아간다.
        ref.invalidate(translationModelListProvider);
      }
      final rateLimited = error is ApiException && error.statusCode == 429;
      _fail(
        card,
        rateLimited && card.modelId != null
            ? rateLimitMessage
            : switch (error) {
                ApiException(:final message) => message,
                _ => _failedMessage,
              },
        rateLimited: rateLimited,
        modelUnavailable: modelUnavailable,
        needsLanguagePack:
            error is OfflineTranslationException && error.needsLanguagePack,
      );
    }
  }

  void _fail(
    VoiceCard card,
    String message, {
    bool rateLimited = false,
    bool modelUnavailable = false,
    bool needsLanguagePack = false,
  }) {
    final current = _card(card.id);
    if (current == null) return;
    _replace(
      current.copyWith(
        status: VoiceCardStatus.failed,
        errorMessage: message,
        rateLimited: rateLimited,
        modelUnavailable: modelUnavailable,
        needsLanguagePack: needsLanguagePack,
      ),
    );
  }
}

final voiceTranslationProvider =
    NotifierProvider<VoiceTranslationNotifier, VoiceTranslationState>(
      VoiceTranslationNotifier.new,
    );
