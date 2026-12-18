import '../../core/network/api_exception.dart';
import '../../core/network/connection_failure.dart';
import '../../providers/assistant/assistant_state.dart';
import '../../repositories/auth/auth_exceptions.dart';
import '../../services/assistant_api_service.dart';
import 'assistant_phrases.dart';

/// 요청 실패를 말풍선으로 어떻게 보일지.
class AssistantFailureView {
  const AssistantFailureView(
    this.text, {
    this.kind = AssistantBubbleKind.error,
    this.canRetry = false,
    this.conversationEnded = false,
  });

  final String text;
  final AssistantBubbleKind kind;

  /// 다시 보내면 결과가 달라질 수 있어 "다시 시도" 버튼을 두는지.
  final bool canRetry;

  /// 대화가 서버에서 사라져 대화 ID를 버려야 하는지.
  final bool conversationEnded;
}

/// 요청 실패를 안내 문구와 말풍선 종류로 바꾼다(offline.md, limits-and-errors.md).
/// 오프라인·응답 지연·서버 오류·로그인 만료를 구분한다.
abstract final class AssistantFailurePresenter {
  /// 보여 줄 것이 없으면(로그인 세션이 바뀌어 대화를 비운 경우) null.
  static AssistantFailureView? describe(Object error) {
    if (error is SessionChangedException) return null;
    if (error is SessionExpiredException) {
      return const AssistantFailureView(AssistantPhrases.sessionExpired);
    }
    if (error is! ApiException) {
      return const AssistantFailureView(
        AssistantPhrases.serverError,
        canRetry: true,
      );
    }
    if (error.isNetworkError) {
      return switch (error.connectionFailure) {
        ConnectionFailure.timedOut => const AssistantFailureView(
          AssistantPhrases.slow,
          kind: AssistantBubbleKind.slow,
          canRetry: true,
        ),
        ConnectionFailure.rejected => const AssistantFailureView(
          AssistantPhrases.serverError,
          canRetry: true,
        ),
        ConnectionFailure.unreachable ||
        ConnectionFailure.interrupted ||
        null => const AssistantFailureView(
          AssistantPhrases.offline,
          kind: AssistantBubbleKind.offline,
          canRetry: true,
        ),
      };
    }
    // 다시 보내도 같은 결과인 실패(로그인 만료, 너무 긺, 잘못된 요청)만 다시 시도 버튼을 두지 않는다.
    // 입력란에 다른 글이 있어 문장을 되돌리지 못해도 다시 시도 버튼으로 보낼 수 있다.
    return switch (error.statusCode) {
      401 => const AssistantFailureView(AssistantPhrases.sessionExpired),
      404 when AssistantApiException.isConversationGone(error) =>
        const AssistantFailureView(
          AssistantPhrases.conversationEnded,
          canRetry: true,
          conversationEnded: true,
        ),
      413 => const AssistantFailureView(AssistantPhrases.tooLong),
      429 => AssistantFailureView(
        AssistantPhrases.tooManyRequests(
          error is AssistantApiException ? error.retryAfter : null,
        ),
        canRetry: true,
      ),
      503 => const AssistantFailureView(
        AssistantPhrases.unavailable,
        canRetry: true,
      ),
      400 => const AssistantFailureView(AssistantPhrases.badRequest),
      _ => const AssistantFailureView(
        AssistantPhrases.serverError,
        canRetry: true,
      ),
    };
  }
}
