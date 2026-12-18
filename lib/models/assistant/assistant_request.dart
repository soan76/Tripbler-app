import 'dart:math';

/// AI 집사 요청 본문(backend/docs/assistant-api/messages.md). 같은 [requestId]로 다시 보내면
/// 서버는 실행하지 않고 처음 응답을 돌려주므로, 재전송은 이 객체를 그대로 다시 보낸다.
class AssistantRequest {
  const AssistantRequest({
    required this.requestId,
    required this.conversationId,
    required this.input,
    required this.context,
    this.lastActionResults = const [],
  });

  /// 앱이 아는 실행 지시 버전.
  static const int actionsVersion = 1;

  final String requestId;
  final String? conversationId;
  final AssistantInput input;
  final AssistantContext context;
  final List<AssistantActionResult> lastActionResults;

  AssistantRequest copyWith({
    String? requestId,
    String? conversationId,
    bool clearConversationId = false,
  }) => AssistantRequest(
    requestId: requestId ?? this.requestId,
    conversationId: clearConversationId
        ? null
        : conversationId ?? this.conversationId,
    input: input,
    context: context,
    lastActionResults: lastActionResults,
  );

  Map<String, dynamic> toJson() => {
    'requestId': requestId,
    'conversationId': conversationId,
    'actionsVersion': actionsVersion,
    'input': input.toJson(),
    'context': context.toJson(),
    'lastActionResults': [
      for (final result in lastActionResults) result.toJson(),
    ],
  };

  static final Random _random = Random.secure();

  /// 무작위 UUID v4.
  static String newRequestId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = [
      for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0'),
    ].join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}

/// 입력: 글, 선택지 답, 위치 답 중 하나.
class AssistantInput {
  const AssistantInput.text(String this.text)
    : type = 'text',
      pendingId = null,
      choiceId = null,
      latitude = null,
      longitude = null;

  const AssistantInput.choice({
    required String this.pendingId,
    required String this.choiceId,
  }) : type = 'choice',
       text = null,
       latitude = null,
       longitude = null;

  const AssistantInput.location({
    required String this.pendingId,
    required double this.latitude,
    required double this.longitude,
  }) : type = 'location',
       text = null,
       choiceId = null;

  final String type;
  final String? text;
  final String? pendingId;
  final String? choiceId;
  final double? latitude;
  final double? longitude;

  bool get isText => type == 'text';

  Map<String, dynamic> toJson() => {
    'type': type,
    'text': text,
    'pendingId': pendingId,
    'choiceId': choiceId,
    // 서버는 소수 7자리까지 받는다(약 1cm).
    'latitude': latitude == null ? null : _round7(latitude!),
    'longitude': longitude == null ? null : _round7(longitude!),
  };

  static double _round7(double value) =>
      (value * 10000000).roundToDouble() / 10000000;
}

/// 요청 때의 앱 상태. 서버는 대화 기억에 쓰고 LLM에는 보내지 않는다.
class AssistantContext {
  const AssistantContext({
    required this.preferredCurrency,
    this.travelCountries = const [],
    this.resultSetId,
    this.placeIds = const [],
    this.selectedPlaceId,
  });

  final String preferredCurrency;
  final List<String> travelCountries;
  final String? resultSetId;

  /// 지도에 보이는 순서의 장소 ID(최대 20개).
  final List<String> placeIds;
  final String? selectedPlaceId;

  static const int maxPlaceIds = 20;
  static const int maxTravelCountries = 20;

  Map<String, dynamic> toJson() {
    final hasMap = placeIds.isNotEmpty || selectedPlaceId != null;
    return {
      'preferredCurrency': preferredCurrency,
      'travelCountries': travelCountries.take(maxTravelCountries).toList(),
      'map': hasMap
          ? {
              'resultSetId': resultSetId,
              'placeIds': placeIds.take(maxPlaceIds).toList(),
              'selectedPlaceId': selectedPlaceId,
            }
          : null,
    };
  }
}

/// 지난 실행 지시의 결과. 다음 요청에 실어 보낸다.
class AssistantActionResult {
  const AssistantActionResult(this.actionId, this.status, [this.errorCode]);

  static const String succeeded = 'succeeded';
  static const String failed = 'failed';
  static const String cancelled = 'cancelled';
  static const String expired = 'expired';
  static const String rejected = 'rejected';

  final String actionId;
  final String status;

  /// 앱이 정한 코드(`^[A-Z_]{1,50}$`). 서버는 로그에만 쓴다.
  final String? errorCode;

  Map<String, dynamic> toJson() => {
    'actionId': actionId,
    'status': status,
    'errorCode': errorCode,
  };
}
