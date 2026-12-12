import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/core/network/api_exception.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart';
import 'package:tripbler/screens/translation_home_screen.dart';
import 'package:tripbler/widgets/translation/translation_input_card.dart';
import 'package:tripbler/widgets/translation/translation_model_picker.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_text_translation_api.dart';
import '../helpers/translation_home_harness.dart';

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
    Brightness brightness = Brightness.light,
  }) => pumpTranslationHome(
    tester,
    service: service,
    device: device,
    size: size,
    textScale: textScale,
    brightness: brightness,
  );

  final card = find.byType(TranslationInputCard);

  testWidgets('기본 언어는 영어 → 한국어이고 교환하면 자리를 바꾼다', (tester) async {
    final container = await pump(tester);
    expect(
      tester.getCenter(find.text('영어')).dx,
      lessThan(tester.getCenter(find.text('한국어')).dx),
    );
    await tester.tap(find.byTooltip('언어 바꾸기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      tester.getCenter(find.text('한국어')).dx,
      lessThan(tester.getCenter(find.text('영어')).dx),
    );
    final state = container.read(photoTranslationProvider);
    expect(state.sourceLanguageCode, 'ko');
    expect(state.targetLanguageCode, 'en');
  });

  testWidgets('반대쪽과 같은 언어를 고르면 맞바꾸고 자동 감지면 교환을 막는다', (tester) async {
    final container = await pump(tester);
    await tester.tap(find.text('영어'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '한국어'));
    await tester.pumpAndSettle();
    var state = container.read(photoTranslationProvider);
    expect((state.sourceLanguageCode, state.targetLanguageCode), ('ko', 'en'));

    await tester.tap(find.text('한국어'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '자동 감지'));
    await tester.pumpAndSettle();
    final swap = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.swap_horiz),
        matching: find.byType(IconButton),
      ),
    );
    expect(swap.onPressed, isNull);

    // 원문이 자동 감지일 때 번역 언어를 바꿔도 자동 감지는 번역 언어가 되지 않는다.
    await tester.tap(find.text('영어'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, '자동 감지'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, '일본어'));
    await tester.pumpAndSettle();
    state = container.read(photoTranslationProvider);
    expect(
      (state.sourceLanguageCode, state.targetLanguageCode),
      ('auto', 'ja'),
    );
  });

  testWidgets('입력을 멈추면 구분선 아래에 결과를 보이고, 긴 글은 카드 안에서 스크롤한다', (tester) async {
    await pump(tester);
    final before = tester.getRect(card);
    final text = 'long text line ' * 60;
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(const Duration(milliseconds: 700));
    expect(service.calls, isEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    final result = find.text('통:${text.trim()}');
    expect(result, findsOneWidget);
    expect(
      tester.getTopLeft(result).dy,
      greaterThan(tester.getBottomLeft(find.byType(TextField)).dy),
    );
    expect(tester.getRect(card), before);
    expect(
      find.byTooltip(TranslationHomeScreen.cameraTooltip).hitTestable(),
      findsOneWidget,
    );
    await tester.dragUntilVisible(
      find.byType(Divider),
      card,
      const Offset(0, -150),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('실패하면 다시 시도 버튼과 이전 번역을 보인다', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'hi');
    await tester.pump(const Duration(seconds: 1));
    service.errors['bye'] = const ApiException(message: '연결 실패');
    await tester.enterText(find.byType(TextField), 'bye');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.textContaining(TranslationInputCard.failedLabel), findsOne);
    expect(find.text(TranslationInputCard.previousLabel), findsOneWidget);
    expect(find.text('통:hi'), findsOneWidget);
    service.errors.clear();
    await tester.tap(find.text(TranslationInputCard.retryLabel));
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.text('통:bye'), findsOneWidget);
  });

  testWidgets('키보드가 열리면 카드 위 끝은 그대로 두고 아래를 키보드 위로 올리고, 닫히면 되돌린다', (
    tester,
  ) async {
    await pump(tester);
    final before = tester.getRect(card);
    await tester.enterText(find.byType(TextField), 'hi');
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pump();
    await tester.pump();
    final open = tester.getRect(card);
    expect(open.top, before.top);
    expect(open.bottom, 740 - 280 - 8);
    expect(find.text(TranslationInputCard.languagePackLabel), findsNothing);
    expect(find.byTooltip(TranslationHomeScreen.cameraTooltip), findsOneWidget);
    // 높이가 바뀌어도 입력 초점과 글을 잃지 않는다.
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(card), before);
    expect(find.text('hi'), findsOneWidget);
    expect(find.text(TranslationInputCard.languagePackLabel), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('로그인 세션이 바뀌면 입력한 글을 비운다', (tester) async {
    final container = await pump(tester);
    await tester.enterText(find.byType(TextField), 'secret');
    await tester.pump(const Duration(seconds: 1));
    (container.read(authProvider.notifier) as FakeAuthNotifier).signOut();
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('secret'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('짧은 화면에서 키보드가 열리면 버튼 줄을 숨긴다', (tester) async {
    await pump(tester, size: const Size(320, 480));
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pump();
    await tester.pump();
    expect(find.byTooltip(TranslationHomeScreen.cameraTooltip), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('모델은 버튼 위 목록에서 고른다', (tester) async {
    final container = await pump(tester);
    final picker = find.byType(TranslationModelPicker);
    await tester.pumpAndSettle();
    expect(find.text('Gemini X'), findsOneWidget);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    final items = find.byType(MenuItemButton);
    expect(items, findsNWidgets(2));
    expect(
      tester.getRect(items.last).bottom,
      lessThanOrEqualTo(tester.getRect(picker).top),
    );
    await tester.tap(find.widgetWithText(MenuItemButton, 'GPT X'));
    await tester.pumpAndSettle();
    expect(container.read(translationModelProvider), 'gpt-x');
    expect(find.text('GPT X'), findsOneWidget);
  });

  testWidgets('모델 목록의 불러오는 중·실패·빈 목록을 구분하고 다시 불러올 수 있다', (tester) async {
    final gate = service.modelsGate = Completer<void>();
    final container = await pump(tester);
    final picker = find.byType(TranslationModelPicker);
    Finder item(String label) => find.widgetWithText(MenuItemButton, label);

    await tester.tap(picker);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(TranslationModelPicker.unselectedLabel), findsOneWidget);
    expect(find.byType(MenuItemButton), findsOneWidget);
    expect(item(TranslationModelPicker.loadingLabel), findsOneWidget);
    expect(item(TranslationModelPicker.reloadLabel), findsNothing);

    service.modelsError = const ApiException(message: '연결 실패');
    gate.complete();
    await tester.pumpAndSettle();
    expect(item(TranslationModelPicker.failedLabel), findsOneWidget);
    expect(item(TranslationModelPicker.loadingLabel), findsNothing);
    expect(
      tester.getRect(find.byType(MenuItemButton).last).bottom,
      lessThanOrEqualTo(tester.getRect(picker).top),
    );

    service
      ..modelsError = null
      ..models = const [];
    await tester.tap(item(TranslationModelPicker.reloadLabel));
    await tester.pumpAndSettle();
    expect(item(TranslationModelPicker.emptyLabel), findsOneWidget);
    expect(item(TranslationModelPicker.failedLabel), findsNothing);

    // 빈 목록이었다가 다시 받기에 실패하면 실패로 보인다.
    service.modelsError = const ApiException(message: '연결 실패');
    await tester.tap(item(TranslationModelPicker.reloadLabel));
    await tester.pumpAndSettle();
    expect(item(TranslationModelPicker.failedLabel), findsOneWidget);
    expect(item(TranslationModelPicker.emptyLabel), findsNothing);

    service
      ..modelsError = null
      ..models = fakeTranslationModels;
    await tester.tap(item(TranslationModelPicker.reloadLabel));
    await tester.pumpAndSettle();
    expect(item('GPT X'), findsOneWidget);
    expect(item(TranslationModelPicker.emptyLabel), findsNothing);

    // 이미 받은 목록은 다시 받다 실패해도 남는다.
    service.modelsError = const ApiException(message: '연결 실패');
    container.invalidate(translationModelListProvider);
    await tester.pumpAndSettle();
    expect(item('GPT X'), findsOneWidget);
  });

  testWidgets('번역을 마치면 실제로 쓴 모델을 보인다', (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'hi');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(
      find.text(TranslationInputCard.usedModelLabel('Gemini X')),
      findsOneWidget,
    );
  });

  testWidgets('음성 버튼은 준비 중 안내만 보이고 카메라 버튼은 카메라를 연다', (tester) async {
    final container = await pump(tester);
    await tester.tap(find.byTooltip(TranslationHomeScreen.voiceTooltip));
    await tester.pumpAndSettle();
    expect(find.text(TranslationHomeScreen.voiceMessage), findsOneWidget);
    expect(
      tester.getRect(find.text(TranslationHomeScreen.voiceMessage)).bottom,
      lessThan(
        tester.getRect(find.byTooltip(TranslationHomeScreen.voiceTooltip)).top,
      ),
    );
    await tester.tap(find.byTooltip(TranslationHomeScreen.cameraTooltip));
    expect(container.read(translationCameraOpenProvider), isTrue);
    await tester.pumpAndSettle(const Duration(seconds: 3));
  });

  for (final size in const [
    Size(340, 740),
    Size(320, 640),
    Size(320, 480),
    Size(740, 340),
  ]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('$size 글자 $scale배에서 넘치지 않는다', (tester) async {
        for (final brightness in Brightness.values) {
          await pump(
            tester,
            size: size,
            textScale: scale,
            brightness: brightness,
          );
          expect(tester.takeException(), isNull);
        }
        await tester.enterText(find.byType(TextField), 'hi ' * 100);
        tester.view.viewInsets = FakeViewPadding(bottom: size.height * .45);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
