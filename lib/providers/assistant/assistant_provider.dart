import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_exception.dart';
import '../../models/assistant/assistant_request.dart';
import '../../models/assistant/assistant_response.dart';
import '../../presentation/assistant/assistant_failure_presenter.dart';
import '../../presentation/assistant/assistant_phrases.dart';
import '../../repositories/auth/auth_exceptions.dart';
import '../../services/assistant_api_service.dart';
import '../../services/map/location_service.dart';
import '../auth/auth_provider.dart';
import '../tab_provider.dart';
import 'assistant_action_runner.dart';
import 'assistant_action_tracker.dart';
import 'assistant_dependencies.dart';
import 'assistant_message_sender.dart';
import 'assistant_state.dart';

export 'assistant_state.dart';

/// AI 집사 대화. 사용자 입력을 요청으로 보내고, 응답을 말풍선·지시 실행으로 반영한다
/// (backend/docs/assistant-api.md, docs/ai-assistant/03-tool-execution).
///
/// - 지금 요청과 다른 `requestId`의 응답은 버린다. 로그인 세션이 바뀌면 대화를 모두 비운다.
/// - 전송·자동 복구는 [AssistantMessageSender], 지시 실행·결과 보관은 [AssistantActionTracker],
///   실패 안내 문구는 [AssistantFailurePresenter]가 맡는다.
class AssistantNotifier extends Notifier<AssistantState> {
  /// 문장 상한(코드 포인트, 계약 7절).
  static const int maxTextLength = 500;

  /// 다음 요청에 실을 지시 결과 상한.
  static const int maxActionResults = AssistantActionTracker.maxResults;

  late AssistantMessageSender _sender;
  late AssistantActionTracker _actions;
  late DateTime Function() _now;

  String? _conversationId;
  String? _currentRequestId;

  /// 요청마다 올린다. 이보다 앞선 요청의 결과는 반영하지 않는다.
  int _generation = 0;
  int _bubbleSeq = 0;

  /// 지금 질문([AssistantState.pending])의 만료 시각. 답 요청이 실패하면 이 전까지만 질문을 되돌린다.
  DateTime? _pendingExpiresAt;

  @override
  AssistantState build() {
    _sender = AssistantMessageSender(
      ref.read(assistantApiServiceProvider),
      ref.read(authorizedRequestRunnerProvider),
    );
    _actions = AssistantActionTracker(AssistantActionRunner(ref));
    _now = ref.read(assistantClockProvider);

    // 로그아웃·계정 변경: 진행 중인 요청과 남은 지시를 모두 버린다.
    ref.listen(
      authProvider.select((auth) => (auth.sessionId, auth.isAuthenticated)),
      (previous, next) {
        if (previous != null &&
            (previous.$1 != next.$1 || previous.$2 != next.$2)) {
          _resetConversation();
        }
      },
    );
    return const AssistantState();
  }

  bool get _isSignedIn => ref.read(authProvider).isAuthenticated;

  // ----- 사용자 입력 -----

  /// 글 요청. 비었거나 로그인하지 않았거나 응답·위치를 기다리는 중이면 보내지 않는다
  /// (로그인 안내는 화면이 맡는다).
  Future<void> sendText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || !_isSignedIn || state.isBusy) return;
    _addBubble(AssistantBubbleRole.user, trimmed);
    if (trimmed.runes.length > maxTextLength) {
      _addBubble(
        AssistantBubbleRole.assistant,
        AssistantPhrases.tooLong,
        kind: AssistantBubbleKind.error,
      );
      _restoreDraft(trimmed);
      return;
    }
    await _submit(AssistantInput.text(trimmed), retryText: trimmed);
  }

  /// 다시 시도: 같은 문장을 새 requestId로 한 번 보낸다. 말풍선은 다시 만들지 않는다.
  Future<void> retry(String text) async {
    if (!_isSignedIn || state.isBusy) return;
    await _submit(AssistantInput.text(text), retryText: text);
  }

  /// 선택지 답. 위치 요청과 함께 오는 대기 작업은 [sendLocation]으로 답한다.
  Future<void> choose(AssistantChoice choice) async {
    final pending = state.pending;
    if (pending == null || !_isSignedIn || state.isBusy) return;
    _addBubble(
      AssistantBubbleRole.user,
      AssistantPhrases.message(choice.label),
    );
    await _submit(
      AssistantInput.choice(
        pendingId: pending.pendingId,
        choiceId: choice.choiceId,
      ),
    );
  }

  /// 위치 요청에 현재 위치로 답한다. 위치를 찾지 못하면 보내지 않고 안내한다.
  Future<void> sendLocation() async {
    final pending = state.pending;
    if (pending == null ||
        pending.kind != AssistantPending.location ||
        !_isSignedIn ||
        state.isBusy) {
      return;
    }
    final generation = _generation;
    state = state.copyWith(isLocating: true);
    try {
      final position = await ref.read(assistantPositionProvider)();
      if (!ref.mounted || generation != _generation) return;
      state = state.copyWith(isLocating: false);
      _addBubble(AssistantBubbleRole.user, '현재 위치를 보냈어요.');
      await _submit(
        AssistantInput.location(
          pendingId: pending.pendingId,
          latitude: position.latitude,
          longitude: position.longitude,
        ),
      );
    } catch (error) {
      if (!ref.mounted || generation != _generation) return;
      debugPrint('집사 위치 확인 실패: ${error.runtimeType}');
      state = state.copyWith(isLocating: false);
      _addBubble(
        AssistantBubbleRole.assistant,
        error is LocationServiceException
            ? '${AssistantPhrases.locationFailed} ${error.message}'
            : AssistantPhrases.locationFailed,
        kind: AssistantBubbleKind.error,
      );
    }
  }

  /// 처리 중인 요청이나 위치 찾기 취소. 화면은 바로 대기 상태로 돌아가고 늦은 응답·위치는 버린다.
  void cancel() {
    final requestId = _currentRequestId;
    if (requestId == null && !state.isLocating) return;
    _generation++;
    _currentRequestId = null;
    state = state.copyWith(isSending: false, isLocating: false);
    _addBubble(AssistantBubbleRole.assistant, AssistantPhrases.cancelled);
    if (requestId != null) _sender.cancelQuietly(requestId);
  }

  /// "결과 보기": 사용자가 탭을 옮겨 미뤄 둔 지시를 만료와 상관없이 실행한다.
  void openDeferredResult(String actionId) {
    final action = _actions.takeDeferred(actionId);
    _clearResultButton(actionId);
    if (action == null) return;
    final outcome = _actions.execute(action);
    if (outcome.text != null) {
      _addBubble(AssistantBubbleRole.assistant, outcome.text!);
    }
  }

  /// 새 대화: 서버 대화를 지우고 화면을 비운다.
  void startNewConversation() {
    final conversationId = _conversationId;
    final requestId = _currentRequestId;
    _resetConversation();
    if (!_isSignedIn) return;
    if (requestId != null) _sender.cancelQuietly(requestId);
    if (conversationId != null) {
      _sender.deleteConversationQuietly(conversationId);
    }
  }

  // ----- 요청 -----

  Future<void> _submit(AssistantInput input, {String? retryText}) async {
    final generation = ++_generation;
    // 결과는 응답을 받은 뒤에 비운다. 취소·실패한 요청의 결과는 다음 요청에 다시 싣는다
    // (서버는 같은 actionId 결과를 한 번만 기록한다).
    final results = _actions.resultsToSend();
    final answeredPending = input.isText ? null : state.pending;
    final request = AssistantRequest(
      requestId: AssistantRequest.newRequestId(),
      conversationId: _conversationId,
      input: input,
      context: ref.read(assistantContextReaderProvider)(
        resultSetId: _actions.shownResultSetId,
        shownPlaceIds: _actions.shownPlaceIds,
      ),
      lastActionResults: results,
    );
    _currentRequestId = request.requestId;
    final tabAtSend = ref.read(tabProvider).selectedIndex;
    final sentAt = _now();
    state = state.copyWith(isSending: true, clearPending: true);

    final AssistantResponse response;
    try {
      response = await _sender.send(
        request,
        isActive: () => ref.mounted && generation == _generation,
        onRestart: (restarted) {
          _conversationId = null;
          _actions.forgetShownList();
          _currentRequestId = restarted.requestId;
        },
      );
    } catch (error) {
      if (!ref.mounted || generation != _generation) return;
      _currentRequestId = null;
      state = state.copyWith(isSending: false);
      _showFailure(error, retryText: retryText);
      _restorePending(answeredPending, error);
      return;
    }
    if (!ref.mounted ||
        generation != _generation ||
        response.requestId != _currentRequestId) {
      return;
    }
    _currentRequestId = null;
    _actions.removeSent(results);
    state = state.copyWith(isSending: false);
    _handleResponse(response, tabAtSend: tabAtSend, sentAt: sentAt);
  }

  // ----- 응답 -----

  void _handleResponse(
    AssistantResponse response, {
    required int tabAtSend,
    required DateTime sentAt,
  }) {
    if (response.conversationId != null) {
      _conversationId = response.conversationId;
    }
    if (response.status == AssistantResponse.cancelled) {
      // 취소·대체는 화면에서 이미 처리했다.
      return;
    }
    if (response.actionsVersion > AssistantRequest.actionsVersion) {
      for (final action in response.actions) {
        _actions.record(
          AssistantActionResult(
            action.actionId,
            AssistantActionResult.rejected,
            'UNSUPPORTED_VERSION',
          ),
        );
      }
      _addBubble(
        AssistantBubbleRole.assistant,
        AssistantPhrases.unsupportedAction,
      );
      return;
    }

    if (response.message != null ||
        (response.actions.isEmpty && response.pending == null)) {
      _addBubble(
        AssistantBubbleRole.assistant,
        AssistantPhrases.message(response.message, status: response.status),
        kind: response.status == AssistantResponse.failed
            ? AssistantBubbleKind.error
            : AssistantBubbleKind.normal,
      );
    }

    final movedAway = ref.read(tabProvider).selectedIndex != tabAtSend;
    for (final action in response.actions) {
      if (!_actions.markSeen(action.actionId)) continue;
      if (movedAway && action.movesScreen) {
        // 사용자를 원래 화면에서 끌고 가지 않는다. 결과 보기 버튼만 둔다.
        _actions.defer(action);
        _addBubble(
          AssistantBubbleRole.assistant,
          '결과가 준비됐어요.',
          resultActionId: action.actionId,
        );
        continue;
      }
      if (_now().difference(sentAt) > action.expiresIn) {
        _actions.record(
          AssistantActionResult(action.actionId, AssistantActionResult.expired),
        );
        _addBubble(AssistantBubbleRole.assistant, AssistantPhrases.expired);
        continue;
      }
      final outcome = _actions.execute(action);
      if (outcome.text != null) {
        _addBubble(
          AssistantBubbleRole.assistant,
          outcome.text!,
          kind: outcome.succeeded
              ? AssistantBubbleKind.normal
              : AssistantBubbleKind.error,
        );
      }
    }

    final pending = response.pending;
    if (pending != null) {
      _addBubble(
        AssistantBubbleRole.assistant,
        AssistantPhrases.message(
          pending.question,
          status: AssistantResponse.needsInput,
        ),
      );
      _pendingExpiresAt = _now().add(pending.expiresIn);
      state = state.copyWith(pending: pending);
    }
  }

  // ----- 실패 -----

  void _showFailure(Object error, {String? retryText}) {
    final view = AssistantFailurePresenter.describe(error);
    if (view == null) return;
    // 보내지 못한 문장은 실패 종류와 상관없이 입력란에 되돌린다(offline.md).
    if (retryText != null) _restoreDraft(retryText);
    if (error is! ApiException && error is! SessionExpiredException) {
      debugPrint('집사 요청 실패: ${error.runtimeType}');
    }
    if (view.conversationEnded) {
      _conversationId = null;
      _actions.forgetShownList();
    }
    _addBubble(
      AssistantBubbleRole.assistant,
      view.text,
      kind: view.kind,
      retryText: view.canRetry ? retryText : null,
    );
  }

  /// 선택지·위치 답을 보내지 못했으면 질문 버튼을 되돌려 다시 답할 수 있게 한다.
  /// 만료됐거나 대화가 서버에서 사라졌으면 되돌리지 않는다.
  void _restorePending(AssistantPending? pending, Object error) {
    final expiresAt = _pendingExpiresAt;
    if (pending == null ||
        expiresAt == null ||
        !_now().isBefore(expiresAt) ||
        AssistantApiException.isConversationGone(error) ||
        error is SessionChangedException) {
      return;
    }
    state = state.copyWith(pending: pending);
  }

  // ----- 상태 도우미 -----

  void _addBubble(
    AssistantBubbleRole role,
    String text, {
    AssistantBubbleKind kind = AssistantBubbleKind.normal,
    String? retryText,
    String? resultActionId,
  }) {
    if (!ref.mounted) return;
    state = state.copyWith(
      bubbles: [
        ...state.bubbles,
        AssistantBubble(
          id: ++_bubbleSeq,
          role: role,
          text: text,
          kind: kind,
          retryText: retryText,
          resultActionId: resultActionId,
        ),
      ],
    );
  }

  void _clearResultButton(String actionId) {
    state = state.copyWith(
      bubbles: [
        for (final bubble in state.bubbles)
          bubble.resultActionId == actionId
              ? bubble.withoutResultAction()
              : bubble,
      ],
    );
  }

  void _restoreDraft(String text) {
    state = state.copyWith(
      draftToRestore: text,
      draftRevision: state.draftRevision + 1,
    );
  }

  void _resetConversation() {
    _generation++;
    _conversationId = null;
    _currentRequestId = null;
    _actions.clear();
    _pendingExpiresAt = null;
    if (ref.mounted) {
      state = AssistantState(draftRevision: state.draftRevision);
    }
  }
}

final assistantProvider = NotifierProvider<AssistantNotifier, AssistantState>(
  AssistantNotifier.new,
);
