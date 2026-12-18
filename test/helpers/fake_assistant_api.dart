import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tripbler/core/network/connection_failure.dart';
import 'package:tripbler/models/assistant/assistant_request.dart';
import 'package:tripbler/models/assistant/assistant_response.dart';
import 'package:tripbler/providers/assistant/assistant_dependencies.dart';
import 'package:tripbler/providers/assistant/assistant_provider.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/map/map_provider.dart';
import 'package:tripbler/providers/tab_provider.dart';
import 'package:tripbler/services/assistant_api_service.dart';

import 'fake_auth_notifier.dart';
import 'fake_place_api.dart';

/// 요청을 기록하고, 테스트가 정한 응답이나 오류를 차례로 돌려주는 집사 API 대역.
class FakeAssistantApi extends AssistantApiService {
  FakeAssistantApi()
    : super(client: MockClient((_) async => http.Response('', 500)));

  final List<AssistantRequest> sent = [];
  final List<String> cancelled = [];
  final List<String> deleted = [];

  /// 응답(AssistantResponse Function(요청)), 오류(Object), 또는 Completer.
  final List<Object> replies = [];

  @override
  Future<AssistantResponse> sendMessage(
    AssistantRequest request, {
    required String authorizationHeader,
  }) async {
    sent.add(request);
    final reply = replies.removeAt(0);
    return switch (reply) {
      final AssistantResponse Function(AssistantRequest) build => build(
        request,
      ),
      final Completer<AssistantResponse> completer => completer.future,
      _ => throw reply,
    };
  }

  @override
  Future<void> cancel(
    String requestId, {
    required String authorizationHeader,
  }) async => cancelled.add(requestId);

  @override
  Future<void> deleteConversation(
    String conversationId, {
    required String authorizationHeader,
  }) async => deleted.add(conversationId);
}

AssistantResponse Function(AssistantRequest) reply({
  String status = AssistantResponse.completed,
  AssistantTemplate? message,
  List<AssistantAction> actions = const [],
  AssistantPending? pending,
  int actionsVersion = 1,
}) =>
    (request) => AssistantResponse(
      requestId: request.requestId,
      conversationId: request.conversationId ?? 'c_1',
      turnSeq: 1,
      actionsVersion: actionsVersion,
      status: status,
      errorCode: null,
      retryAfterSeconds: null,
      message: message,
      actions: actions,
      pending: pending,
    );

Map<String, dynamic> placeJson(String id) => {
  'id': id,
  'name': '카페 $id',
  'latitude': 34.7,
  'longitude': 135.5,
  'address': '주소 $id',
  'rating': 4.5,
  'category': 'cafe',
  'openNow': true,
  'openingHours': null,
};

AssistantAction showPlaces(
  String actionId, {
  List<String> ids = const ['p1', 'p2'],
}) => AssistantAction(
  actionId: actionId,
  type: AssistantAction.showPlaces,
  expiresIn: const Duration(seconds: 60),
  data: {
    'resultSetId': 'rs_1',
    'places': [for (final id in ids) placeJson(id)],
  },
  succeeded: AssistantTemplate('place.found', {
    'count': ids.length,
    'label': '카페',
  }),
  failed: const AssistantTemplate('place.showFailed'),
);

Position testPosition() => Position(
  latitude: 34.70,
  longitude: 135.50,
  timestamp: DateTime(2026),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

const AssistantPending pendingChoiceUsd = AssistantPending(
  pendingId: 'p1',
  kind: AssistantPending.choice,
  question: AssistantTemplate('ask.currency'),
  choices: [
    AssistantChoice(
      'c1',
      AssistantTemplate('choice.currency', {'currency': 'USD'}),
    ),
  ],
  expiresIn: Duration(minutes: 5),
);

const AssistantPending pendingLocationAsk = AssistantPending(
  pendingId: 'p2',
  kind: AssistantPending.location,
  question: AssistantTemplate('ask.location'),
  choices: [],
  expiresIn: Duration(minutes: 5),
);

const serverDown = AssistantApiException(message: 'x', statusCode: 500);
const offline = AssistantApiException(
  message: 'x',
  connectionFailure: ConnectionFailure.unreachable,
);

/// 집사 Notifier 테스트 준비: 대역 API·로그인·시계·위치와 지도 문맥을 갖춘 컨테이너.
/// 집사 화면(홈)에서 보낸 것으로 시작한다. 테스트의 `setUp`에서 [setUp]을 부른다.
class AssistantHarness {
  late FakeAssistantApi api;
  late FakeAuthNotifier auth;
  late DateTime now;
  late ProviderContainer container;
  late Future<Position> Function() locate;

  void setUp() {
    api = FakeAssistantApi();
    auth = FakeAuthNotifier();
    now = DateTime(2026, 12, 17, 10);
    locate = () async => testPosition();
    container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        authProvider.overrideWith(() => auth),
        authorizedRequestRunnerProvider.overrideWithValue(passThroughRunner),
        assistantApiServiceProvider.overrideWithValue(api),
        assistantClockProvider.overrideWithValue(() => now),
        placeApiServiceProvider.overrideWithValue(HeldPlaceApi()),
        assistantContextReaderProvider.overrideWithValue(({
          String? resultSetId,
          List<String>? shownPlaceIds,
        }) {
          final map = container.read(mapProvider);
          final ids = [for (final p in map.searchResults) p.id];
          return AssistantContext(
            preferredCurrency: 'KRW',
            resultSetId:
                shownPlaceIds != null && ids.join() == shownPlaceIds.join()
                ? resultSetId
                : null,
            placeIds: ids,
            selectedPlaceId: map.selectedPlace?.id,
          );
        }),
        assistantPositionProvider.overrideWithValue(() => locate()),
      ],
    );
    container.read(tabProvider.notifier).selectHome();
    container.listen(assistantProvider, (_, _) {});
  }

  AssistantNotifier notifier() => container.read(assistantProvider.notifier);
  AssistantState state() => container.read(assistantProvider);
  List<String> texts() => [for (final b in state().bubbles) b.text];
}
