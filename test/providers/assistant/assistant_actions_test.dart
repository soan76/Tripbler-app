import 'package:flutter_test/flutter_test.dart';
import 'dart:async';

import 'package:tripbler/models/assistant/assistant_request.dart';
import 'package:tripbler/models/assistant/assistant_response.dart';
import 'package:tripbler/presentation/assistant/assistant_phrases.dart';
import 'package:tripbler/providers/map/map_provider.dart';
import 'package:tripbler/providers/tab_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart';

import '../../helpers/fake_assistant_api.dart';

/// 응답의 실행 지시: 실행·중복·미루기·만료·거절과 결과 보고.
void main() {
  final h = AssistantHarness();
  setUp(h.setUp);

  test('지도 표시 지시는 지도 탭으로 옮기고 결과를 다음 요청에 싣는다', () async {
    h.api.replies
      ..add(
        reply(
          status: AssistantResponse.needsAppAction,
          actions: [showPlaces('a1')],
        ),
      )
      ..add(reply(message: const AssistantTemplate('greeting.default')));

    await h.notifier().sendText('우메다 카페');

    expect(h.container.read(tabProvider).selectedIndex, 1);
    expect(
      [for (final p in h.container.read(mapProvider).searchResults) p.id],
      ['p1', 'p2'],
    );
    expect(h.texts().last, contains('2곳을 지도에 표시했어요'));
    // 지도로 넘어가 말풍선이 안 보이므로 같은 문구를 지도 검색창 아래에도 둔다.
    expect(h.container.read(mapProvider).assistantNotice, h.texts().last);

    await h.notifier().sendText('고마워');
    final next = h.api.sent.last;
    expect(next.lastActionResults.single.actionId, 'a1');
    expect(
      next.lastActionResults.single.status,
      AssistantActionResult.succeeded,
    );
    expect(next.context.resultSetId, 'rs_1');
    expect(next.context.placeIds, ['p1', 'p2']);
  });

  test('같은 actionId는 한 번만 실행한다', () async {
    final action = showPlaces('a1');
    h.api.replies
      ..add(reply(status: AssistantResponse.needsAppAction, actions: [action]))
      ..add(reply(status: AssistantResponse.needsAppAction, actions: [action]));

    await h.notifier().sendText('카페');
    h.container.read(mapProvider.notifier).clearSearch();
    h.container.read(tabProvider.notifier).selectHome();
    await h.notifier().sendText('카페');

    expect(h.container.read(mapProvider).searchResults, isEmpty);
    expect(h.container.read(tabProvider).isHomeSelected, isTrue);
  });

  test('응답을 기다리는 동안 탭을 옮겼으면 결과 보기 버튼만 두고, 누르면 실행한다', () async {
    final completer = Completer<AssistantResponse>();
    h.api.replies.add(completer);

    final sending = h.notifier().sendText('카페');
    h.container.read(tabProvider.notifier).selectTab(0);
    completer.complete(
      reply(
        status: AssistantResponse.needsAppAction,
        actions: [showPlaces('a1')],
      )(h.api.sent.single),
    );
    await sending;

    expect(h.container.read(tabProvider).selectedIndex, 0);
    final bubble = h.state().bubbles.last;
    expect(bubble.resultActionId, 'a1');

    // 만료(60초)가 지나도 사용자가 누르면 실행한다.
    h.now = h.now.add(const Duration(minutes: 5));
    h.notifier().openDeferredResult('a1');
    expect(h.container.read(tabProvider).selectedIndex, 1);
    expect(h.state().bubbles.any((b) => b.resultActionId != null), isFalse);
  });

  test('만료된 지시는 실행하지 않고 expired로 보낸다', () async {
    final completer = Completer<AssistantResponse>();
    h.api.replies
      ..add(completer)
      ..add(reply(message: const AssistantTemplate('greeting.default')));

    final sending = h.notifier().sendText('카페');
    h.now = h.now.add(const Duration(seconds: 61));
    completer.complete(
      reply(
        status: AssistantResponse.needsAppAction,
        actions: [showPlaces('a1')],
      )(h.api.sent.single),
    );
    await sending;

    expect(h.container.read(mapProvider).searchResults, isEmpty);
    expect(h.texts().last, AssistantPhrases.expired);
    await h.notifier().sendText('다음');
    expect(
      h.api.sent.last.lastActionResults.single.status,
      AssistantActionResult.expired,
    );
  });

  test('환산 지시는 받은 환율로 앱이 계산해 보여 준다', () async {
    h.api.replies.add(
      reply(
        status: AssistantResponse.needsAppAction,
        actions: [
          AssistantAction(
            actionId: 'a1',
            type: AssistantAction.exchangeCalculate,
            expiresIn: const Duration(seconds: 60),
            data: {
              'amount': 3E+4,
              'fromCurrency': 'JPY',
              'toCurrency': 'KRW',
              'rate': 9.12,
              'rateDate': '2026-12-16',
              'stale': false,
            },
            succeeded: const AssistantTemplate('exchange.converted'),
            failed: const AssistantTemplate('exchange.calculateFailed'),
          ),
        ],
      ),
    );

    await h.notifier().sendText('3만 엔 얼마야');

    expect(h.texts().last, '30,000 JPY는 약 273,600 KRW예요. 2026-12-16 기준 환율이에요.');
    expect(h.container.read(tabProvider).isHomeSelected, isTrue);
  });

  test('잘못된 지시와 모르는 지시는 실행하지 않고 rejected로 보낸다', () async {
    h.api.replies
      ..add(
        reply(
          status: AssistantResponse.needsAppAction,
          actions: [
            const AssistantAction(
              actionId: 'a1',
              type: AssistantAction.tabOpen,
              expiresIn: Duration(seconds: 60),
              data: {'tab': 'settings'},
              succeeded: null,
              failed: null,
            ),
            const AssistantAction(
              actionId: 'a2',
              type: 'schedule.add',
              expiresIn: Duration(seconds: 60),
              data: {},
              succeeded: null,
              failed: null,
            ),
          ],
        ),
      )
      ..add(reply(message: const AssistantTemplate('greeting.default')));

    await h.notifier().sendText('설정 열어');
    expect(h.container.read(tabProvider).isHomeSelected, isTrue);
    expect(h.texts().last, AssistantPhrases.unsupportedAction);

    await h.notifier().sendText('다음');
    expect(
      [for (final r in h.api.sent.last.lastActionResults) r.status],
      [AssistantActionResult.rejected, AssistantActionResult.rejected],
    );
  });

  test('화면 열기 지시는 번역 탭의 해당 화면을 연다', () async {
    h.api.replies.add(
      reply(
        status: AssistantResponse.needsAppAction,
        actions: const [
          AssistantAction(
            actionId: 'a1',
            type: AssistantAction.screenOpen,
            expiresIn: Duration(seconds: 60),
            data: {'screen': 'voice_translation'},
            succeeded: AssistantTemplate('app.opened', {
              'target': 'voice_translation',
            }),
            failed: null,
          ),
        ],
      ),
    );

    await h.notifier().sendText('음성 번역 열어');

    expect(h.container.read(tabProvider).selectedIndex, 2);
    expect(
      h.container.read(translationTabViewProvider),
      TranslationTabView.voice,
    );
    expect(h.texts().last, '음성 번역 화면을 열었어요.');
  });

  test('더 높은 지시 버전은 실행하지 않는다', () async {
    h.api.replies.add(
      reply(
        status: AssistantResponse.needsAppAction,
        actionsVersion: 2,
        actions: [showPlaces('a1')],
      ),
    );

    await h.notifier().sendText('카페');

    expect(h.container.read(mapProvider).searchResults, isEmpty);
    expect(h.texts().last, AssistantPhrases.unsupportedAction);
  });

  test('취소한 요청의 지시 결과는 다음 요청에 다시 싣는다', () async {
    final completer = Completer<AssistantResponse>();
    h.api.replies
      ..add(
        reply(
          status: AssistantResponse.needsAppAction,
          actions: [showPlaces('a1')],
        ),
      )
      ..add(completer)
      ..add(reply(message: const AssistantTemplate('greeting.default')))
      ..add(reply(message: const AssistantTemplate('greeting.default')));
    await h.notifier().sendText('카페');
    h.container.read(tabProvider.notifier).selectHome();

    final sending = h.notifier().sendText('고마워');
    expect(h.api.sent[1].lastActionResults.single.actionId, 'a1');
    h.notifier().cancel();
    completer.completeError(serverDown);
    await sending;

    await h.notifier().sendText('다음');
    expect(h.api.sent[2].lastActionResults.single.actionId, 'a1');

    // 응답을 받은 뒤에는 비운다.
    await h.notifier().sendText('그다음');
    expect(h.api.sent[3].lastActionResults, isEmpty);
  });

  test('로그아웃으로 버린 대화의 지시 결과는 되돌리지 않는다', () async {
    final completer = Completer<AssistantResponse>();
    h.api.replies
      ..add(
        reply(
          status: AssistantResponse.needsAppAction,
          actions: [showPlaces('a1')],
        ),
      )
      ..add(completer)
      ..add(reply(message: const AssistantTemplate('greeting.default')));
    await h.notifier().sendText('카페');
    h.container.read(tabProvider.notifier).selectHome();

    final sending = h.notifier().sendText('고마워');
    h.auth.signOut();
    await Future<void>.delayed(Duration.zero);
    completer.completeError(serverDown);
    await sending;
    h.auth.signIn();

    await h.notifier().sendText('다시');
    expect(h.api.sent.last.lastActionResults, isEmpty);
  });
}
