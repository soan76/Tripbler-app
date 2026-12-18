/// AI 집사 응답(`POST /api/v1/assistant/messages`, backend/docs/assistant-api/messages.md).
///
/// 모르는 `status`·`type`·`templateId`도 그대로 읽는다. 처리 방법은 Notifier와 문구 쪽이 정한다.
/// 필수 값(`requestId`, `status`)이 없거나 형식이 다르면 [FormatException]을 던진다.
class AssistantResponse {
  const AssistantResponse({
    required this.requestId,
    required this.conversationId,
    required this.turnSeq,
    required this.actionsVersion,
    required this.status,
    required this.errorCode,
    required this.retryAfterSeconds,
    required this.message,
    required this.actions,
    required this.pending,
  });

  static const String completed = 'completed';
  static const String needsAppAction = 'needs_app_action';
  static const String needsInput = 'needs_input';
  static const String unsupported = 'unsupported';
  static const String failed = 'failed';
  static const String cancelled = 'cancelled';

  final String requestId;
  final String? conversationId;
  final int? turnSeq;
  final int actionsVersion;
  final String status;
  final String? errorCode;
  final int? retryAfterSeconds;
  final AssistantTemplate? message;
  final List<AssistantAction> actions;
  final AssistantPending? pending;

  factory AssistantResponse.fromJson(Map<String, dynamic> json) {
    final requestId = json['requestId'];
    final status = json['status'];
    if (requestId is! String || status is! String) {
      throw const FormatException('집사 응답에 requestId나 status가 없습니다.');
    }
    final actions = json['actions'];
    return AssistantResponse(
      requestId: requestId,
      conversationId: _string(json['conversationId']),
      turnSeq: _int(json['turnSeq']),
      actionsVersion: _int(json['actionsVersion']) ?? 1,
      status: status,
      errorCode: _string(json['errorCode']),
      retryAfterSeconds: _int(json['retryAfterSeconds']),
      message: AssistantTemplate.tryParse(json['message']),
      actions: actions is List
          ? [for (final action in actions) ?AssistantAction.tryParse(action)]
          : const [],
      pending: AssistantPending.tryParse(json['pending']),
    );
  }
}

/// 서버가 보낸 문구 템플릿. 문장은 앱이 만든다.
class AssistantTemplate {
  const AssistantTemplate(this.templateId, [this.values = const {}]);

  final String templateId;
  final Map<String, dynamic> values;

  static AssistantTemplate? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['templateId'];
    if (id is! String || id.isEmpty) return null;
    final values = json['values'];
    return AssistantTemplate(
      id,
      values is Map ? Map<String, dynamic>.from(values) : const {},
    );
  }
}

/// 실행 지시. [data]는 [type]별 형식이며 실행 전에 다시 검증한다.
class AssistantAction {
  const AssistantAction({
    required this.actionId,
    required this.type,
    required this.expiresIn,
    required this.data,
    required this.succeeded,
    required this.failed,
  });

  static const String showPlaces = 'map.showPlaces';
  static const String showPlaceDetail = 'map.showPlaceDetail';
  static const String exchangeCalculate = 'exchange.calculate';
  static const String tabOpen = 'tab.open';
  static const String screenOpen = 'screen.open';

  final String actionId;
  final String type;
  final Duration expiresIn;
  final Map<String, dynamic> data;
  final AssistantTemplate? succeeded;
  final AssistantTemplate? failed;

  /// 다른 탭으로 데려가는 지시. 응답을 기다리는 동안 사용자가 탭을 옮겼으면 바로 실행하지 않는다.
  bool get movesScreen =>
      type == showPlaces || type == tabOpen || type == screenOpen;

  static AssistantAction? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['actionId'];
    final type = json['type'];
    if (id is! String || id.isEmpty || type is! String) return null;
    final data = json['data'];
    final messages = json['messages'];
    return AssistantAction(
      actionId: id,
      type: type,
      expiresIn: Duration(seconds: _int(json['expiresInSeconds']) ?? 60),
      data: data is Map ? Map<String, dynamic>.from(data) : const {},
      succeeded: messages is Map
          ? AssistantTemplate.tryParse(messages['succeeded'])
          : null,
      failed: messages is Map
          ? AssistantTemplate.tryParse(messages['failed'])
          : null,
    );
  }
}

/// 대기 작업(되묻기, 선택지, 이어서 할지, 위치 요청).
class AssistantPending {
  const AssistantPending({
    required this.pendingId,
    required this.kind,
    required this.question,
    required this.choices,
    required this.expiresIn,
  });

  static const String clarification = 'clarification';
  static const String choice = 'choice';
  static const String continueKind = 'continue';
  static const String location = 'location';

  final String pendingId;
  final String kind;
  final AssistantTemplate? question;
  final List<AssistantChoice> choices;
  final Duration expiresIn;

  static AssistantPending? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['pendingId'];
    final kind = json['kind'];
    if (id is! String || kind is! String) return null;
    final choices = json['choices'];
    return AssistantPending(
      pendingId: id,
      kind: kind,
      question: AssistantTemplate.tryParse(json['question']),
      choices: choices is List
          ? [for (final choice in choices) ?AssistantChoice.tryParse(choice)]
          : const [],
      expiresIn: Duration(seconds: _int(json['expiresInSeconds']) ?? 300),
    );
  }
}

class AssistantChoice {
  const AssistantChoice(this.choiceId, this.label);

  final String choiceId;
  final AssistantTemplate? label;

  static AssistantChoice? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['choiceId'];
    if (id is! String || id.isEmpty) return null;
    return AssistantChoice(id, AssistantTemplate.tryParse(json['label']));
  }
}

String? _string(Object? value) => value is String ? value : null;

int? _int(Object? value) => value is int
    ? value
    : value is num && value == value.roundToDouble()
    ? value.toInt()
    : null;
