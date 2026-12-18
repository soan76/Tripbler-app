import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/network/api_exception.dart';
import '../../core/network/connection_failure.dart';
import '../../models/assistant/assistant_request.dart';
import '../../models/assistant/assistant_response.dart';
import '../../services/assistant_api_service.dart';
import '../auth/auth_provider.dart';

/// 집사 API 호출과 자동 복구(backend/docs/assistant-api/lifecycle.md).
///
/// - 응답을 못 받으면(연결 실패) 같은 requestId로 한 번만 자동 재전송한다.
/// - 대화가 서버에서 사라졌으면(404) 글 요청만 새 대화·새 requestId로 한 번 다시 보낸다.
class AssistantMessageSender {
  AssistantMessageSender(this._api, this._authorizedRequest);

  final AssistantApiService _api;
  final AuthorizedRequestRunner _authorizedRequest;

  /// [isActive]가 false가 되면(취소, 대화 비움) 복구하지 않고 오류를 그대로 던진다.
  /// 새 대화로 다시 보낼 때는 그 요청을 [onRestart]로 알린다.
  Future<AssistantResponse> send(
    AssistantRequest request, {
    required bool Function() isActive,
    required void Function(AssistantRequest restarted) onRestart,
  }) async {
    var current = request;
    var resent = false;
    var restarted = false;
    while (true) {
      try {
        return await _authorizedRequest(
          (header) => _api.sendMessage(current, authorizationHeader: header),
        );
      } on ApiException catch (error) {
        if (!isActive()) rethrow;
        final lostConnection =
            error.connectionFailure == ConnectionFailure.unreachable ||
            error.connectionFailure == ConnectionFailure.interrupted;
        if (error.isNetworkError && lostConnection && !resent) {
          // 서버는 같은 requestId를 다시 실행하지 않으므로 안전하다.
          resent = true;
          continue;
        }
        if (AssistantApiException.isConversationGone(error) &&
            current.input.isText &&
            !restarted) {
          restarted = true;
          current = current.copyWith(
            requestId: AssistantRequest.newRequestId(),
            clearConversationId: true,
          );
          onRestart(current);
          continue;
        }
        rethrow;
      }
    }
  }

  /// 결과를 기다리지 않는 취소. 실패해도 서버가 시간이 지나면 정리한다.
  void cancelQuietly(String requestId) => unawaited(
    _quietly(
      () => _authorizedRequest(
        (header) => _api.cancel(requestId, authorizationHeader: header),
      ),
    ),
  );

  /// 결과를 기다리지 않는 대화 삭제.
  void deleteConversationQuietly(String conversationId) => unawaited(
    _quietly(
      () => _authorizedRequest(
        (header) => _api.deleteConversation(
          conversationId,
          authorizationHeader: header,
        ),
      ),
    ),
  );

  static Future<void> _quietly(Future<void> Function() request) async {
    try {
      await request();
    } catch (error) {
      debugPrint('집사 정리 요청 실패: ${error.runtimeType}');
    }
  }
}
