import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:tripbler/core/network/connection_failure.dart';
import 'package:tripbler/models/assistant/assistant_request.dart';
import 'package:tripbler/models/assistant/assistant_response.dart';
import 'package:tripbler/presentation/assistant/assistant_phrases.dart';
import 'package:tripbler/providers/assistant/assistant_dependencies.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/tab_provider.dart';
import 'package:tripbler/screens/assistant_screen.dart';
import 'package:tripbler/services/assistant_api_service.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_place_api.dart';
import '../helpers/fake_assistant_api.dart'
    show FakeAssistantApi, pendingLocationAsk, reply;

void main() {
  late FakeAssistantApi api;

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    bool signedIn = true,
    double textScale = 1,
    Future<Position> Function()? locate,
  }) async {
    api = FakeAssistantApi();
    final container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        authProvider.overrideWith(
          () => FakeAuthNotifier(initiallySignedIn: signedIn),
        ),
        authorizedRequestRunnerProvider.overrideWithValue(passThroughRunner),
        assistantApiServiceProvider.overrideWithValue(api),
        assistantContextReaderProvider.overrideWithValue(
          ({String? resultSetId, List<String>? shownPlaceIds}) =>
              const AssistantContext(preferredCurrency: 'KRW'),
        ),
        if (locate != null) assistantPositionProvider.overrideWithValue(locate),
      ],
    );
    container.read(tabProvider.notifier).selectHome();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(body: AssistantScreen()),
        ),
      ),
    );
    return container;
  }

  Future<void> send(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    // 보내기 버튼은 글자가 들어온 뒤 다시 그려져야 켜진다.
    await tester.pump();
    await tester.tap(find.byTooltip('보내기'));
    await tester.pump();
    await tester.pump();
  }

  testWidgets('로그인하지 않았으면 로그인 안내를 보여 준다', (tester) async {
    await pump(tester, signedIn: false);
    expect(find.text('AI 집사는 로그인 후 쓸 수 있어요'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('연결이 안 되면 오프라인 안내와 버튼 4개를 보이고, 버튼은 서버 호출 없이 탭을 연다', (
    tester,
  ) async {
    final container = await pump(tester);
    const offline = AssistantApiException(
      message: 'x',
      connectionFailure: ConnectionFailure.unreachable,
    );
    api.replies
      ..add(offline)
      ..add(offline);

    await send(tester, '카페 찾아줘');

    expect(find.text(AssistantPhrases.offline), findsOneWidget);
    expect(find.text(AssistantPhrases.offlineHint), findsOneWidget);
    for (final label in ['일정', '번역', '환율', '다시 시도']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // 보내지 못한 문장은 입력란에 남는다.
    expect(find.widgetWithText(TextField, '카페 찾아줘'), findsOneWidget);

    await tester.tap(find.text('일정'));
    await tester.pump();
    expect(container.read(tabProvider).selectedIndex, 3);
    expect(api.sent, hasLength(2));
  });

  testWidgets('선택지를 버튼으로 보여 주고 누르면 답한다', (tester) async {
    await pump(tester);
    api.replies
      ..add(
        reply(
          status: AssistantResponse.needsInput,
          pending: const AssistantPending(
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
          ),
        ),
      )
      ..add(reply(message: const AssistantTemplate('greeting.default')));

    await send(tester, '100달러');
    expect(find.text('어느 통화를 말씀하시는 건가요?'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, '미국 달러(USD)'));
    await tester.pump();
    await tester.pump();

    expect(api.sent.last.input.choiceId, 'c1');
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('빈 문장이면 보내기 버튼이 꺼져 있고 글자를 넣으면 켜진다', (tester) async {
    await pump(tester);
    IconButton sendButton() =>
        tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.send));

    expect(sendButton().onPressed, isNull);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(sendButton().onPressed, isNull);

    await tester.enterText(find.byType(TextField), '카페 찾아줘');
    await tester.pump();
    expect(sendButton().onPressed, isNotNull);
    expect(
      tester.getSize(find.byTooltip('보내기')).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('작은 화면·큰 글자에서도 오프라인 안내와 버튼이 잘리지 않고 낭독기가 읽는다', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();

    await pump(tester, textScale: 2);
    const offline = AssistantApiException(
      message: 'x',
      connectionFailure: ConnectionFailure.unreachable,
    );
    api.replies
      ..add(offline)
      ..add(offline);
    await send(tester, '카페 찾아줘');

    expect(tester.takeException(), isNull);
    final list = tester.getRect(find.byType(ListView));
    await tester.scrollUntilVisible(
      find.text('다시 시도'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    for (final label in ['일정', '번역', '환율', '다시 시도']) {
      final button = find.ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      );
      final rect = tester.getRect(button);
      expect(rect.left, greaterThanOrEqualTo(list.left), reason: label);
      expect(rect.right, lessThanOrEqualTo(list.right), reason: label);
      expect(rect.height, greaterThanOrEqualTo(48), reason: label);
      expect(find.bySemanticsLabel(RegExp(label)), findsWidgets, reason: label);
    }
    expect(
      find.bySemanticsLabel(
        RegExp(RegExp.escape(AssistantPhrases.offlineHint)),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
  testWidgets('응답을 기다리는 동안 입력란에서 보내도 보내지 않고 글을 남긴다', (tester) async {
    await pump(tester);
    final completer = Completer<AssistantResponse>();
    api.replies.add(completer);
    await send(tester, '카페');

    await tester.enterText(find.byType(TextField), '식당');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();

    expect(api.sent, hasLength(1));
    expect(find.widgetWithText(TextField, '식당'), findsOneWidget);
    completer.complete(
      reply(message: const AssistantTemplate('greeting.default'))(
        api.sent.single,
      ),
    );
    await tester.pump();
  });

  testWidgets('기다리는 동안 쓴 글은 덮어쓰지 않고, 보내지 못한 문장은 다시 시도로 남긴다', (tester) async {
    await pump(tester);
    final completer = Completer<AssistantResponse>();
    api.replies.add(completer);
    await send(tester, '카페 찾아줘');

    await tester.enterText(find.byType(TextField), '새로 쓰는 글');
    completer.completeError(
      const AssistantApiException(message: 'x', statusCode: 429),
    );
    await tester.pump();
    await tester.pump();

    expect(find.widgetWithText(TextField, '새로 쓰는 글'), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);
  });

  testWidgets('위치를 찾는 동안 취소 버튼을 보이고 누르면 취소한다', (tester) async {
    final position = Completer<Position>();
    await pump(tester, locate: () => position.future);
    api.replies.add(
      reply(status: AssistantResponse.needsInput, pending: pendingLocationAsk),
    );
    await send(tester, '근처 카페');

    await tester.tap(find.text('현재 위치 보내기'));
    await tester.pump();
    expect(find.text('현재 위치를 확인하고 있어요'), findsOneWidget);

    await tester.tap(find.byTooltip('요청 취소'));
    await tester.pump();

    expect(find.text('현재 위치를 확인하고 있어요'), findsNothing);
    expect(find.text(AssistantPhrases.cancelled), findsOneWidget);
    expect(find.byTooltip('보내기'), findsOneWidget);
  });
}
