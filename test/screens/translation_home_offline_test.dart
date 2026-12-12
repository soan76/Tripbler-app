import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/screens/translation_home_screen.dart';
import 'package:tripbler/widgets/translation/translation_input_card.dart';

import '../helpers/fake_text_translation_api.dart';
import '../helpers/translation_home_harness.dart';

// 번역 기본 화면의 오프라인 안내와 언어팩 버튼.

void main() {
  late FakeTextApi service;
  late FakeDevice device;
  setUp(() {
    service = FakeTextApi();
    device = FakeDevice();
  });

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    Size size = const Size(360, 740),
    double textScale = 1,
  }) => pumpTranslationHome(
    tester,
    service: service,
    device: device,
    size: size,
    textScale: textScale,
  );

  final card = find.byType(TranslationInputCard);
  final offlineLabel = find.text(TranslationHomeScreen.offlineLabel);
  final packNeeded = find.text(TranslationHomeScreen.packNeededLabel);
  final packButton = find.widgetWithText(
    OutlinedButton,
    TranslationInputCard.languagePackLabel,
  );

  testWidgets('연결할 수 없으면 기기 번역 결과와 오프라인 안내를 보이고, 온라인 번역을 마치면 지운다', (
    tester,
  ) async {
    service.errors['hi'] = fakeUnreachable;
    await pump(tester);
    await tester.pumpAndSettle();
    expect(offlineLabel, findsNothing);
    expect(packNeeded, findsNothing);
    await tester.enterText(find.byType(TextField), 'hi');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('기기:hi'), findsOneWidget);
    expect(offlineLabel, findsOneWidget);
    expect(find.textContaining('번역 모델'), findsNothing);
    expect(tester.getTopLeft(offlineLabel).dx, 16);
    expect(
      tester.getTopLeft(offlineLabel).dy,
      greaterThan(tester.getBottomLeft(card).dy),
    );

    // 키보드가 열리면 안내만 카드와 키보드 사이에 남긴다.
    final top = tester.getRect(card).top;
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pump();
    await tester.pump();
    expect(packButton, findsNothing);
    expect(tester.getRect(card).top, top);
    expect(tester.getRect(offlineLabel).bottom, lessThanOrEqualTo(740 - 280));
    expect(
      tester.getRect(offlineLabel).top,
      greaterThanOrEqualTo(tester.getRect(card).bottom),
    );
    tester.view.viewInsets = FakeViewPadding.zero;

    await tester.enterText(find.byType(TextField), 'bye');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('통:bye'), findsOneWidget);
    expect(offlineLabel, findsNothing);
  });

  testWidgets('고른 언어의 언어팩이 없을 때만 필요하다고 알리고, 버튼으로 언어팩 창을 연다', (tester) async {
    device.installed = {'ja', 'zh'};
    final container = await pump(tester);
    await tester.pumpAndSettle();
    expect(packNeeded, findsOneWidget);
    final notifier = container.read(photoTranslationProvider.notifier);
    notifier.changeLanguages(source: 'ja', target: 'en');
    await tester.pumpAndSettle();
    expect(packNeeded, findsNothing);
    notifier.changeLanguages(source: 'auto', target: 'ko');
    await tester.pumpAndSettle();
    expect(packNeeded, findsOneWidget);
    notifier.changeLanguages(source: 'ko', target: 'ko');
    await tester.pumpAndSettle();
    expect(packNeeded, findsNothing);

    expect(tester.getSize(packButton).height, greaterThanOrEqualTo(48));
    await tester.tap(packButton);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('언어팩을 확인하지 못하면 필요하다고 알리지 않는다', (tester) async {
    device.checkError = StateError('확인 실패');
    await pump(tester);
    await tester.pumpAndSettle();
    expect(packNeeded, findsNothing);
    expect(packButton, findsOneWidget);
  });

  testWidgets('연결할 수 없고 언어팩도 없으면 다시 시도와 언어팩 다운로드를 보인다', (tester) async {
    device.installed = {};
    service.errors['hi'] = fakeUnreachable;
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'hi');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('언어팩이 필요해요'), findsOneWidget);
    expect(offlineLabel, findsNothing);
    expect(find.text(TranslationInputCard.retryLabel), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: card,
        matching: find.text(TranslationInputCard.languagePackLabel),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  for (final size in const [Size(340, 740), Size(320, 640), Size(320, 480)]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('언어팩 안내와 버튼이 겹치지 않는다: $size 글자 $scale', (tester) async {
        device.installed = {};
        await pump(tester, size: size, textScale: scale);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(packNeeded).overlaps(tester.getRect(packButton)),
          isFalse,
        );
        expect(tester.getRect(packButton).right, size.width - 16);
      });
    }
  }
}
