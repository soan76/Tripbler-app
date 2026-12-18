import '../../models/assistant/assistant_request.dart';
import '../../models/assistant/assistant_response.dart';
import 'assistant_action_runner.dart';

/// 한 대화에서 실행 지시를 관리한다(backend/docs/assistant-api/actions.md).
///
/// - 같은 actionId는 한 번만 실행한다.
/// - 실행 결과는 다음 요청의 `lastActionResults`로 보낼 때까지 최대 [maxResults]개 보관한다.
/// - 탭을 옮겨 미뤄 둔 지시("결과 보기")와 지도에 보여 준 목록을 기억한다.
class AssistantActionTracker {
  AssistantActionTracker(this._runner);

  /// 다음 요청에 실을 지시 결과 상한.
  static const int maxResults = 5;

  final AssistantActionRunner _runner;
  final Set<String> _executedIds = {};
  final List<AssistantActionResult> _results = [];
  final Map<String, AssistantAction> _deferred = {};

  String? _shownResultSetId;
  List<String>? _shownPlaceIds;

  /// 집사가 지도에 보여 준 결과 목록 ID와 장소 ID(요청 문맥에 싣는다).
  String? get shownResultSetId => _shownResultSetId;
  List<String>? get shownPlaceIds => _shownPlaceIds;

  /// 처음 보는 actionId면 true. 같은 지시를 다시 받으면 false다.
  bool markSeen(String actionId) => _executedIds.add(actionId);

  /// 다음 요청에 실을 결과의 복사본.
  List<AssistantActionResult> resultsToSend() => List.of(_results);

  /// 응답을 받은 요청에 실었던 결과만 지운다. 그 사이 새로 쌓인 결과는 남긴다.
  void removeSent(List<AssistantActionResult> sent) {
    _results.removeWhere(
      (result) => sent.any((item) => identical(item, result)),
    );
  }

  void record(AssistantActionResult result) {
    _results.add(result);
    if (_results.length > maxResults) {
      _results.removeRange(0, _results.length - maxResults);
    }
  }

  void defer(AssistantAction action) => _deferred[action.actionId] = action;

  AssistantAction? takeDeferred(String actionId) => _deferred.remove(actionId);

  /// 지시를 실행하고 결과를 기록한다. 장소 목록을 보여 줬으면 그 목록을 기억한다.
  AssistantActionOutcome execute(AssistantAction action) {
    final outcome = _runner.run(action);
    record(
      AssistantActionResult(action.actionId, outcome.status, outcome.errorCode),
    );
    if (action.type == AssistantAction.showPlaces && outcome.succeeded) {
      final resultSetId = action.data['resultSetId'];
      final places = action.data['places'] as List;
      _shownResultSetId = resultSetId is String ? resultSetId : null;
      _shownPlaceIds = [
        for (final place in places) (place as Map)['id'].toString(),
      ];
    }
    return outcome;
  }

  void forgetShownList() {
    _shownResultSetId = null;
    _shownPlaceIds = null;
  }

  /// 대화를 버릴 때(새 대화, 로그아웃) 모두 비운다.
  void clear() {
    _executedIds.clear();
    _results.clear();
    _deferred.clear();
    forgetShownList();
  }
}
