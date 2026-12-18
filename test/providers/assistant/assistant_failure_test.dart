import 'package:flutter_test/flutter_test.dart';
import 'dart:async';

import 'package:tripbler/core/network/connection_failure.dart';
import 'package:tripbler/models/assistant/assistant_response.dart';
import 'package:tripbler/presentation/assistant/assistant_phrases.dart';
import 'package:tripbler/providers/assistant/assistant_provider.dart';
import 'package:tripbler/services/assistant_api_service.dart';

import '../../helpers/fake_assistant_api.dart';

/// 요청 실패: 자동 재전송·새 대화 복구와 실패 안내, 문장·질문 되돌리기.
void main() {
  final h = AssistantHarness();
  setUp(h.setUp);

  test('연결이 안 되면 같은 requestId로 한 번만 다시 보내고, 그래도 안 되면 오프라인 안내다', () async {
    const offline = AssistantApiException(
      message: 'x',
      connectionFailure: ConnectionFailure.unreachable,
    );
    h.api.replies
      ..add(offline)
      ..add(offline);

    await h.notifier().sendText('카페 찾아줘');

    expect(h.api.sent, hasLength(2));
    expect(h.api.sent[0].requestId, h.api.sent[1].requestId);
    final bubble = h.state().bubbles.last;
    expect(bubble.kind, AssistantBubbleKind.offline);
    expect(bubble.text, AssistantPhrases.offline);
    expect(bubble.retryText, '카페 찾아줘');
    expect(h.state().draftToRestore, '카페 찾아줘');

    // 다시 시도는 새 requestId로 한 번 보낸다(말풍선은 새로 만들지 않는다).
    h.api.replies.add(
      reply(message: const AssistantTemplate('greeting.default')),
    );
    final before = h.state().bubbles.length;
    await h.notifier().retry('카페 찾아줘');
    expect(h.api.sent, hasLength(3));
    expect(h.api.sent[2].requestId, isNot(h.api.sent[0].requestId));
    expect(h.state().bubbles.length, before + 1);
  });

  test('응답이 늦으면 다시 보내지 않고 늦다고 알린다', () async {
    h.api.replies.add(
      const AssistantApiException(
        message: 'x',
        connectionFailure: ConnectionFailure.timedOut,
      ),
    );

    await h.notifier().sendText('카페');

    expect(h.api.sent, hasLength(1));
    expect(h.state().bubbles.last.kind, AssistantBubbleKind.slow);
    expect(h.texts().last, AssistantPhrases.slow);
  });

  test('대화가 서버에서 사라졌으면 글 요청만 새 대화로 한 번 다시 보낸다', () async {
    h.api.replies
      ..add(reply(message: const AssistantTemplate('greeting.default')))
      ..add(
        const AssistantApiException(
          message: 'x',
          statusCode: 404,
          code: AssistantApiException.conversationNotFound,
        ),
      )
      ..add(reply(message: const AssistantTemplate('greeting.default')));

    await h.notifier().sendText('안녕');
    await h.notifier().sendText('아까 그거');

    expect(h.api.sent, hasLength(3));
    expect(h.api.sent[1].conversationId, 'c_1');
    expect(h.api.sent[2].conversationId, isNull);
    expect(h.api.sent[2].requestId, isNot(h.api.sent[1].requestId));
    expect(h.texts().last, startsWith('안녕하세요.'));
  });

  test('429면 다시 시도할 시간을 알린다', () async {
    h.api.replies.add(
      const AssistantApiException(
        message: 'x',
        statusCode: 429,
        retryAfter: Duration(seconds: 30),
      ),
    );

    await h.notifier().sendText('안녕');

    expect(h.texts().last, '요청이 많아요. 30초 뒤에 다시 시도해 주세요.');
  });

  test('대화 없음이 아닌 404는 대화를 유지하고 서버 오류로 안내한다', () async {
    h.api.replies
      ..add(reply(message: const AssistantTemplate('greeting.default')))
      ..add(const AssistantApiException(message: 'x', statusCode: 404))
      ..add(reply(message: const AssistantTemplate('greeting.default')));
    await h.notifier().sendText('안녕');

    await h.notifier().sendText('카페');
    expect(h.api.sent, hasLength(2));
    expect(h.texts().last, AssistantPhrases.serverError);
    expect(h.state().bubbles.last.retryText, '카페');

    await h.notifier().sendText('다시');
    expect(h.api.sent.last.conversationId, 'c_1');
  });

  test('429와 대화 종료는 다시 시도 버튼을 둔다', () async {
    const gone = AssistantApiException(
      message: 'x',
      statusCode: 404,
      code: AssistantApiException.conversationNotFound,
    );
    h.api.replies
      ..add(const AssistantApiException(message: 'x', statusCode: 429))
      ..add(gone)
      ..add(gone);

    await h.notifier().sendText('카페');
    expect(h.state().bubbles.last.retryText, '카페');

    await h.notifier().sendText('식당');
    expect(h.texts().last, AssistantPhrases.conversationEnded);
    expect(h.state().bubbles.last.retryText, '식당');
  });

  for (final (name, error) in [
    ('401', const AssistantApiException(message: 'x', statusCode: 401)),
    ('400', const AssistantApiException(message: 'x', statusCode: 400)),
    ('413', const AssistantApiException(message: 'x', statusCode: 413)),
    ('429', const AssistantApiException(message: 'x', statusCode: 429)),
    (
      '404',
      const AssistantApiException(
        message: 'x',
        statusCode: 404,
        code: AssistantApiException.conversationNotFound,
      ),
    ),
  ]) {
    test('$name 실패에도 보내지 못한 문장을 입력란에 되돌린다', () async {
      h.api.replies
        ..add(error)
        // 404는 새 대화로 한 번 다시 보낸다.
        ..add(error);

      await h.notifier().sendText('카페 찾아줘');

      expect(h.state().draftToRestore, '카페 찾아줘');
      expect(h.state().draftRevision, 1);
    });
  }

  test('선택지 답을 보내지 못하면 질문 버튼을 되돌린다', () async {
    h.api.replies
      ..add(
        reply(status: AssistantResponse.needsInput, pending: pendingChoiceUsd),
      )
      ..add(serverDown);
    await h.notifier().sendText('100달러');

    await h.notifier().choose(h.state().pending!.choices.single);

    expect(h.state().pending?.pendingId, 'p1');
    expect(h.texts().last, AssistantPhrases.serverError);
  });

  test('위치 답을 보내지 못하면(오프라인) 위치 요청 버튼을 되돌린다', () async {
    h.api.replies
      ..add(
        reply(
          status: AssistantResponse.needsInput,
          pending: pendingLocationAsk,
        ),
      )
      ..add(offline)
      ..add(offline);
    await h.notifier().sendText('근처 카페');

    await h.notifier().sendLocation();

    expect(h.state().pending?.pendingId, 'p2');
    expect(h.state().bubbles.last.kind, AssistantBubbleKind.offline);
  });

  test('질문이 만료된 뒤 실패하면 질문 버튼을 되돌리지 않는다', () async {
    final completer = Completer<AssistantResponse>();
    h.api.replies
      ..add(
        reply(status: AssistantResponse.needsInput, pending: pendingChoiceUsd),
      )
      ..add(completer);
    await h.notifier().sendText('100달러');

    final choosing = h.notifier().choose(h.state().pending!.choices.single);
    h.now = h.now.add(const Duration(minutes: 6));
    completer.completeError(serverDown);
    await choosing;

    expect(h.state().pending, isNull);
  });
}
