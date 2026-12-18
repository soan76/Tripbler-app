import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/assistant/assistant_request.dart';
import 'package:tripbler/models/assistant/assistant_response.dart';

// 집사 요청·응답 형식(backend/docs/assistant-api/messages.md).
void main() {
  test('응답의 모든 필드를 읽는다', () {
    final response = AssistantResponse.fromJson({
      'requestId': 'r1',
      'conversationId': 'c_1',
      'turnSeq': 3,
      'actionsVersion': 1,
      'status': 'needs_input',
      'errorCode': null,
      'retryAfterSeconds': null,
      'message': null,
      'actions': [
        {
          'actionId': 'a1',
          'type': 'map.showPlaces',
          'expiresInSeconds': 60,
          'data': {'resultSetId': 'rs', 'places': []},
          'messages': {
            'succeeded': {
              'templateId': 'place.found',
              'values': {'count': 3, 'label': '카페'},
            },
            'failed': {'templateId': 'place.showFailed', 'values': {}},
          },
        },
      ],
      'pending': {
        'pendingId': 'p1',
        'kind': 'choice',
        'question': {
          'templateId': 'ask.currency',
          'values': {'text': '달러'},
        },
        'choices': [
          {
            'choiceId': 'x',
            'label': {
              'templateId': 'choice.currency',
              'values': {'currency': 'USD'},
            },
          },
        ],
        'expiresInSeconds': 300,
      },
    });

    expect(response.conversationId, 'c_1');
    expect(response.turnSeq, 3);
    expect(response.actions.single.type, AssistantAction.showPlaces);
    expect(response.actions.single.movesScreen, isTrue);
    expect(response.actions.single.expiresIn, const Duration(seconds: 60));
    expect(response.actions.single.succeeded!.values['count'], 3);
    expect(response.pending!.choices.single.label!.values['currency'], 'USD');
    expect(response.pending!.expiresIn, const Duration(minutes: 5));
  });

  test('모르는 status와 type도 버리지 않고, 형식이 깨진 항목만 뺀다', () {
    final response = AssistantResponse.fromJson({
      'requestId': 'r1',
      'status': 'something_new',
      'actions': [
        {'actionId': 'a1', 'type': 'future.thing', 'data': {}},
        {'type': 'no.id'},
        'garbage',
      ],
      'pending': {'kind': 'choice'},
    });

    expect(response.status, 'something_new');
    expect(response.actions.single.type, 'future.thing');
    expect(response.pending, isNull);
    expect(response.message, isNull);
  });

  test('필수 값이 없으면 형식 오류다', () {
    expect(
      () => AssistantResponse.fromJson({'status': 'completed'}),
      throwsFormatException,
    );
  });

  test('요청은 계약 형식으로 보내고 좌표는 소수 7자리로 자른다', () {
    final request = AssistantRequest(
      requestId: AssistantRequest.newRequestId(),
      conversationId: null,
      input: const AssistantInput.location(
        pendingId: 'p1',
        latitude: 34.702512345678,
        longitude: 135.4959,
      ),
      context: const AssistantContext(
        preferredCurrency: 'KRW',
        travelCountries: ['JP'],
      ),
      lastActionResults: const [
        AssistantActionResult('a1', AssistantActionResult.failed, 'MAP_X'),
      ],
    );

    final json = request.toJson();
    expect(json['actionsVersion'], 1);
    expect(json['input'], containsPair('type', 'location'));
    expect(json['input'], containsPair('latitude', 34.7025123));
    expect(json['context'], containsPair('map', null));
    expect(json['lastActionResults'], [
      {'actionId': 'a1', 'status': 'failed', 'errorCode': 'MAP_X'},
    ]);
  });

  test('요청 ID는 UUID v4 형식이고 매번 다르다', () {
    final pattern = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    final ids = {for (var i = 0; i < 50; i++) AssistantRequest.newRequestId()};
    expect(ids, hasLength(50));
    expect(ids.every(pattern.hasMatch), isTrue);
  });

  test('지도 문맥은 장소 ID를 20개까지만 보낸다', () {
    final context = AssistantContext(
      preferredCurrency: 'KRW',
      placeIds: [for (var i = 0; i < 25; i++) 'p$i'],
      selectedPlaceId: 'p1',
    );
    final map = context.toJson()['map'] as Map;
    expect(map['placeIds'], hasLength(20));
    expect(map['selectedPlaceId'], 'p1');
  });
}
