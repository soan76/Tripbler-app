import 'package:flutter_test/flutter_test.dart';
import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:tripbler/models/assistant/assistant_response.dart';
import 'package:tripbler/presentation/assistant/assistant_phrases.dart';
import 'package:tripbler/providers/map/map_provider.dart';

import '../../helpers/fake_assistant_api.dart';

/// 집사 대화 입력·취소·대화 수명(글, 선택지, 위치, 로그아웃, 새 대화).
void main() {
  final h = AssistantHarness();
  setUp(h.setUp);

  test('글을 보내면 사용자·집사 말풍선이 생기고 대화 ID를 이어 쓴다', () async {
    h.api.replies
      ..add(reply(message: const AssistantTemplate('greeting.default')))
      ..add(reply(message: const AssistantTemplate('greeting.default')));

    await h.notifier().sendText('  안녕  ');
    await h.notifier().sendText('또 안녕');

    expect(h.texts().first, '안녕');
    expect(h.texts()[1], startsWith('안녕하세요.'));
    expect(h.api.sent[0].conversationId, isNull);
    expect(h.api.sent[1].conversationId, 'c_1');
    expect(h.api.sent[0].input.text, '안녕');
    expect(h.state().isSending, isFalse);
  });

  test('로그인하지 않았으면 보내지 않는다', () async {
    h.auth.isAuthenticated = false;
    await h.notifier().sendText('안녕');
    expect(h.api.sent, isEmpty);
    expect(h.state().bubbles, isEmpty);
  });

  test('500자를 넘으면 보내지 않고 문장을 입력란에 돌려준다', () async {
    await h.notifier().sendText('가' * 501);
    expect(h.api.sent, isEmpty);
    expect(h.texts().last, AssistantPhrases.tooLong);
    expect(h.state().draftToRestore, '가' * 501);
  });

  test('응답을 기다리는 동안 보낸 글은 무시한다', () async {
    final completer = Completer<AssistantResponse>();
    h.api.replies.add(completer);

    final sending = h.notifier().sendText('카페');
    await h.notifier().sendText('식당');

    expect(h.api.sent, hasLength(1));
    expect(h.texts(), ['카페']);
    completer.complete(
      reply(message: const AssistantTemplate('greeting.default'))(
        h.api.sent.single,
      ),
    );
    await sending;
  });

  test('취소하면 바로 대기 상태로 돌아가고 늦은 응답은 버린다', () async {
    final completer = Completer<AssistantResponse>();
    h.api.replies.add(completer);

    final sending = h.notifier().sendText('카페');
    expect(h.state().isSending, isTrue);
    h.notifier().cancel();
    expect(h.state().isSending, isFalse);
    expect(h.api.cancelled, [h.api.sent.single.requestId]);

    completer.complete(
      reply(
        status: AssistantResponse.needsAppAction,
        actions: [showPlaces('a1')],
      )(h.api.sent.single),
    );
    await sending;

    expect(h.container.read(mapProvider).searchResults, isEmpty);
    expect(h.texts().last, AssistantPhrases.cancelled);
  });

  test('선택지와 위치 요청에 답한다', () async {
    const pendingChoice = AssistantPending(
      pendingId: 'p1',
      kind: AssistantPending.choice,
      question: AssistantTemplate('ask.currency', {'text': '달러'}),
      choices: [
        AssistantChoice(
          'c1',
          AssistantTemplate('choice.currency', {'currency': 'AUD'}),
        ),
      ],
      expiresIn: Duration(minutes: 5),
    );
    const pendingLocation = AssistantPending(
      pendingId: 'p2',
      kind: AssistantPending.location,
      question: AssistantTemplate('ask.location'),
      choices: [],
      expiresIn: Duration(minutes: 5),
    );
    h.api.replies
      ..add(reply(status: AssistantResponse.needsInput, pending: pendingChoice))
      ..add(
        reply(status: AssistantResponse.needsInput, pending: pendingLocation),
      )
      ..add(reply(message: const AssistantTemplate('greeting.default')));

    await h.notifier().sendText('100달러');
    expect(h.texts().last, '어느 통화를 말씀하시는 건가요?');
    await h.notifier().choose(h.state().pending!.choices.single);
    expect(h.api.sent[1].input.type, 'choice');
    expect(h.api.sent[1].input.choiceId, 'c1');
    expect(h.texts()[h.texts().length - 2], '호주 달러(AUD)');

    await h.notifier().sendLocation();
    expect(h.api.sent[2].input.type, 'location');
    expect(h.api.sent[2].input.pendingId, 'p2');
    expect(h.api.sent[2].input.latitude, 34.70);
    expect(h.state().pending, isNull);
  });

  test('위치를 찾는 중에도 취소할 수 있고, 늦게 찾은 위치는 보내지 않는다', () async {
    final position = Completer<Position>();
    h.locate = () => position.future;
    h.api.replies.add(
      reply(status: AssistantResponse.needsInput, pending: pendingLocationAsk),
    );
    await h.notifier().sendText('근처 카페');

    final sending = h.notifier().sendLocation();
    expect(h.state().isLocating, isTrue);
    h.notifier().cancel();
    expect(h.state().isLocating, isFalse);
    expect(h.texts().last, AssistantPhrases.cancelled);
    expect(h.api.cancelled, isEmpty);

    position.complete(testPosition());
    await sending;
    expect(h.api.sent, hasLength(1));
    // 질문은 그대로 남아 다시 답할 수 있다.
    expect(h.state().pending?.pendingId, 'p2');
  });

  test('로그아웃하면 대화와 진행 중인 요청을 버린다', () async {
    final completer = Completer<AssistantResponse>();
    h.api.replies
      ..add(reply(message: const AssistantTemplate('greeting.default')))
      ..add(completer);
    await h.notifier().sendText('안녕');

    final sending = h.notifier().sendText('카페');
    h.auth.signOut();
    await Future<void>.delayed(Duration.zero);
    expect(h.state().bubbles, isEmpty);
    expect(h.state().isSending, isFalse);

    completer.complete(
      reply(
        status: AssistantResponse.needsAppAction,
        actions: [showPlaces('a1')],
      )(h.api.sent.last),
    );
    await sending;
    expect(h.state().bubbles, isEmpty);

    h.auth.signIn();
    h.api.replies.add(
      reply(message: const AssistantTemplate('greeting.default')),
    );
    await h.notifier().sendText('다시');
    expect(h.api.sent.last.conversationId, isNull);
  });

  test('새 대화는 서버 대화를 지우고 화면을 비운다', () async {
    h.api.replies.add(
      reply(message: const AssistantTemplate('greeting.default')),
    );
    await h.notifier().sendText('안녕');

    h.notifier().startNewConversation();
    await Future<void>.delayed(Duration.zero);

    expect(h.api.deleted, ['c_1']);
    expect(h.state().bubbles, isEmpty);
  });
}
