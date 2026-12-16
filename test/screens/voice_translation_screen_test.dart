import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/core/theme/app_theme.dart';
import 'package:tripbler/models/translation/translation_model.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/translation/photo_translation_provider.dart';
import 'package:tripbler/providers/translation/translation_home_provider.dart';
import 'package:tripbler/providers/translation/voice_playback_provider.dart';
import 'package:tripbler/providers/translation/voice_translation_provider.dart';
import 'package:tripbler/screens/voice_translation_screen.dart';
import 'package:tripbler/services/speech_recognition_service.dart';
import 'package:tripbler/services/text_to_speech_service.dart';
import 'package:tripbler/widgets/navigation/navigation_capture_controller.dart';
import 'package:tripbler/widgets/translation/photo/photo_language_pill.dart';
import 'package:tripbler/widgets/translation/voice/voice_mic_hint.dart';
import 'package:tripbler/widgets/translation/voice/voice_translation_card.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_speech_recognition.dart';
import '../helpers/fake_text_to_speech.dart';
import '../helpers/fake_text_translation_api.dart';
import '../helpers/translation_home_harness.dart' show FakeDevice;

class _Harness {
  _Harness(this.container, this.speech, this.tts, this.api, this.capture);
  final ProviderContainer container;
  final FakeSpeech speech;
  final FakeTts tts;
  final FakeTextApi api;
  final NavigationCaptureController capture;

  VoiceTranslationState get state => container.read(voiceTranslationProvider);
}

/// 음성 번역 화면을 띄운다. [active]는 [ValueNotifier]로 바꿀 수 있다.
Future<_Harness> _pump(
  WidgetTester tester, {
  String source = 'ko',
  String target = 'en',
  Size size = const Size(360, 740),
  double textScale = 1,
  ValueNotifier<bool>? active,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final speech = FakeSpeech();
  final tts = FakeTts();
  final api = FakeTextApi();
  final capture = NavigationCaptureController();
  addTearDown(capture.dispose);
  final container = ProviderContainer.test(
    retry: (_, _) => null,
    overrides: [
      authProvider.overrideWith(FakeAuthNotifier.new),
      textTranslationApiServiceProvider.overrideWithValue(api),
      authorizedRequestRunnerProvider.overrideWithValue(
        <T>(Future<T> Function(String) request) => request('Bearer t'),
      ),
      offlinePhotoTranslationProvider.overrideWithValue(FakeDevice()),
      speechRecognitionServiceProvider.overrideWithValue(speech),
      textToSpeechServiceProvider.overrideWithValue(tts),
    ],
  );
  container
      .read(photoTranslationProvider.notifier)
      .changeLanguages(source: source, target: target);
  final isActive = active ?? ValueNotifier(true);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: isActive,
                builder: (context, value, _) => VoiceTranslationScreen(
                  navigationCapture: capture,
                  active: value,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return _Harness(container, speech, tts, api, capture);
}

/// 하단 메뉴 마이크를 누른 것처럼 화면이 등록한 동작을 부른다.
Future<void> _tapMic(WidgetTester tester, _Harness h) async {
  h.capture.action.value!();
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('하단 메뉴에 마이크로 연결하고, 처음에는 안내와 "탭하여 말하기" 글자를 보인다', (tester) async {
    final h = await _pump(tester);
    expect(h.capture.kind.value, CaptureKind.mic);
    expect(h.capture.cameraScreen.value, isTrue);
    expect(h.capture.action.value, isNotNull);
    expect(find.text(VoiceTranslationScreen.emptyHint), findsOneWidget);
    expect(find.text('탭하여 말하기'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(VoiceMicHint),
        matching: find.byWidgetPredicate(
          (widget) => widget is ButtonStyleButton || widget is Icon,
        ),
      ),
      findsNothing,
      reason: '누를 수 없는 글자만 둔다',
    );
    expect(tester.getSize(find.byType(VoiceMicHint)).height, 48);
  });

  testWidgets('기기가 언어를 인식하지 못하면 "탭하여 말하기"를 숨기고, 언어를 맞바꾸면 다시 보인다', (
    tester,
  ) async {
    final h = await _pump(tester);
    h.speech.unsupported.add('ko');
    await _tapMic(tester, h);
    await tester.pump();
    expect(h.state.issue, VoiceIssue.localeUnavailable);
    expect(
      find.text('이 기기에서는 한국어 음성 인식을 쓸 수 없어요. 위쪽에서 언어를 바꿔 주세요.'),
      findsOneWidget,
    );
    expect(h.capture.action.value, isNull);
    expect(find.text(VoiceMicHint.tapLabel), findsNothing);
    expect(tester.getSize(find.byType(VoiceMicHint)).height, 48);

    h.container
        .read(photoTranslationProvider.notifier)
        .changeLanguages(source: 'en', target: 'ko');
    await tester.pump();
    expect(find.text(VoiceMicHint.tapLabel), findsOneWidget);
    expect(h.capture.action.value, isNotNull);
  });

  testWidgets('말하면 카드에 원문이 바로 보이고, 끝나면 구분선 아래에 번역이 보인다', (tester) async {
    final h = await _pump(tester);
    await _tapMic(tester, h);
    expect(h.capture.busy.value, isTrue);
    expect(find.text(VoiceMicHint.listeningLabel('한국어')), findsOneWidget);

    h.speech.say('공항까지');
    await tester.pump();
    expect(find.text('공항까지'), findsOneWidget);
    expect(find.text(VoiceTranslationCard.waitingLabel), findsOneWidget);

    h.speech.finish('공항까지 얼마나 걸려요?');
    await tester.pump();
    await tester.pump();
    final card = find.byType(VoiceTranslationCard);
    expect(
      find.descendant(of: card, matching: find.byType(Divider)),
      findsOneWidget,
    );
    final original = tester.getRect(find.text('공항까지 얼마나 걸려요?'));
    final translated = tester.getRect(find.text('통:공항까지 얼마나 걸려요?'));
    expect(original.bottom, lessThan(translated.top));
    expect(h.capture.busy.value, isFalse);
    expect(find.text(VoiceMicHint.tapLabel), findsOneWidget);
  });

  testWidgets('언어 바꾸기 버튼은 오른쪽 화살표이고, 맞바꿔도 방향이 그대로다', (tester) async {
    final h = await _pump(tester);
    final swap = find.byTooltip(PhotoLanguagePill.swapTooltip);
    final arrow = find.descendant(
      of: swap,
      matching: find.byIcon(Icons.arrow_forward),
    );
    expect(arrow, findsOneWidget);
    expect(find.byIcon(Icons.swap_horiz), findsNothing);

    await tester.tap(swap);
    await tester.pumpAndSettle();
    final languages = h.container.read(photoTranslationProvider);
    expect(languages.sourceLanguageCode, 'en');
    expect(languages.targetLanguageCode, 'ko');
    expect(
      tester.getCenter(find.text('영어')).dx,
      lessThan(tester.getCenter(find.text('한국어')).dx),
    );
    expect(arrow, findsOneWidget);
    expect(
      find.descendant(of: swap, matching: find.byType(RotationTransition)),
      findsNothing,
    );
  });

  testWidgets('원문이 자동 감지면 마이크를 막고 출발 언어를 고르게 한다', (tester) async {
    final h = await _pump(tester, source: 'auto', target: 'ko');
    expect(h.capture.action.value, isNull);
    await tester.tap(find.text(VoiceMicHint.pickSourceLabel));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('자동 감지'),
      ),
      findsNothing,
      reason: '음성 화면에서는 자동 감지를 고를 수 없다',
    );
    await tester.tap(find.text('영어').last);
    await tester.pumpAndSettle();
    expect(h.container.read(photoTranslationProvider).sourceLanguageCode, 'en');
    expect(h.capture.action.value, isNotNull);
  });

  testWidgets('권한이 없으면 설정 열기 안내를 보인다', (tester) async {
    final h = await _pump(tester);
    h.speech.availability = SpeechAvailability.permissionDenied;
    await _tapMic(tester, h);
    expect(find.text(VoiceTranslationScreen.permissionMessage), findsOneWidget);
    expect(find.text(VoiceTranslationScreen.openSettingsLabel), findsOneWidget);
  });

  testWidgets('화면이 비활성화되면 듣던 발화를 버린다', (tester) async {
    final active = ValueNotifier(true);
    final h = await _pump(tester, active: active);
    await _tapMic(tester, h);
    h.speech.say('버릴 말');
    await tester.pump();
    expect(find.text('버릴 말'), findsOneWidget);

    active.value = false;
    await tester.pump();
    await tester.pump();
    expect(find.text('버릴 말'), findsNothing);
    expect(h.speech.cancels, 1);
    expect(h.api.calls, isEmpty);
    expect(h.capture.action.value, isNull);
  });

  testWidgets('카드가 쌓이면 맨 아래로 따라가고, 위로 올려 보고 있으면 따라가지 않는다', (tester) async {
    final h = await _pump(tester);
    for (var i = 0; i < 6; i++) {
      await _tapMic(tester, h);
      h.speech.finish('문장 $i 공항까지 얼마나 걸리는지 알려 주세요');
      await tester.pumpAndSettle();
    }
    expect(find.text('통:문장 5 공항까지 얼마나 걸리는지 알려 주세요'), findsOneWidget);
    final list = find.byType(ListView);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).last)
        .position;
    expect(position.pixels, position.maxScrollExtent);

    await tester.drag(list, const Offset(0, 400));
    await tester.pumpAndSettle();
    final scrolledUp = position.pixels;
    expect(scrolledUp, lessThan(position.maxScrollExtent));

    // 위로 올려 둔 동안 마이크를 눌러도(아직 새 카드 전) 끌어내리지 않는다.
    await _tapMic(tester, h);
    await tester.pumpAndSettle();
    expect(position.pixels, scrolledUp);
  });

  for (final (size, scale) in const [
    (Size(320, 480), 2.0),
    (Size(740, 340), 1.3),
  ]) {
    testWidgets('$size 글자 $scale배와 긴 글에서도 넘치지 않는다', (tester) async {
      final h = await _pump(tester, size: size, textScale: scale);
      await _tapMic(tester, h);
      h.speech.finish('아주 긴 문장 ' * 20);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(VoiceTranslationCard), findsOneWidget);
    });
  }

  for (final (size, scale) in const [
    (Size(320, 480), 2.0),
    (Size(740, 340), 1.0),
    (Size(360, 740), 1.0),
  ]) {
    testWidgets('$size 글자 $scale배에서 카드와 권한 안내가 함께 있어도 넘치지 않고 설정 열기에 닿는다', (
      tester,
    ) async {
      final h = await _pump(tester, size: size, textScale: scale);
      await _tapMic(tester, h);
      h.speech.finish('안녕하세요');
      await tester.pumpAndSettle();
      h.speech.availability = SpeechAvailability.permissionDenied;
      await _tapMic(tester, h);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(ListView)).height, greaterThan(0));

      final button = find.text(VoiceTranslationScreen.openSettingsLabel);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      expect(button.hitTestable(), findsOneWidget);
    });
  }

  Future<void> speakCard(WidgetTester tester, _Harness h) async {
    await _tapMic(tester, h);
    h.speech.finish('안녕하세요');
    await tester.pumpAndSettle();
  }

  testWidgets('상대가 말한 카드만 파란색이고, 언어를 맞바꿔도 색이 그대로다', (tester) async {
    final h = await _pump(tester);
    await speakCard(tester, h);
    await _tapMic(tester, h);
    h.speech.finish('Thank you');
    await tester.pumpAndSettle();

    final scheme = AppTheme.lightTheme.colorScheme;
    List<Color?> colors() => [
      for (final card in find.byType(VoiceTranslationCard).evaluate())
        tester
            .widget<Material>(
              find
                  .descendant(
                    of: find.byWidget(card.widget),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .color,
    ];
    final expected = [scheme.surfaceContainerHigh, scheme.primaryContainer];
    expect(colors(), expected);

    h.container
        .read(photoTranslationProvider.notifier)
        .changeLanguages(source: 'en', target: 'ko');
    await tester.pumpAndSettle();
    expect(colors(), expected);
  });

  testWidgets('번역이 끝나면 발음 듣기 버튼으로 번역문을 읽고, 다시 누르면 멈춘다', (tester) async {
    final h = await _pump(tester);
    await _tapMic(tester, h);
    h.speech.say('안녕');
    await tester.pump();
    expect(find.byTooltip(VoiceTranslationCard.playLabel('영어')), findsNothing);
    h.speech.finish('안녕하세요');
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(VoiceTranslationCard.playLabel('영어')));
    await tester.pump();
    expect(h.tts.spoken, [(h.state.cards.single.translated!, 'en')]);
    expect(
      find.byTooltip(VoiceTranslationCard.stopLabel('영어')),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip(VoiceTranslationCard.stopLabel('영어')));
    await tester.pump();
    expect(h.tts.isSpeaking, isFalse);
    expect(
      find.byTooltip(VoiceTranslationCard.playLabel('영어')),
      findsOneWidget,
    );
  });

  testWidgets('듣는 중에는 발음 듣기를 누를 수 없고, 마이크를 누르면 읽기를 멈춘다', (tester) async {
    final h = await _pump(tester);
    await speakCard(tester, h);
    await tester.tap(find.byTooltip(VoiceTranslationCard.playLabel('영어')));
    await tester.pump();
    expect(h.tts.isSpeaking, isTrue);

    await _tapMic(tester, h);
    expect(h.tts.isSpeaking, isFalse);
    expect(h.state.listen, VoiceListenStatus.listening);
    await tester.tap(find.byTooltip(VoiceTranslationCard.playLabel('영어')));
    await tester.pump();
    expect(h.tts.isSpeaking, isFalse);
    h.speech.done();
    await tester.pumpAndSettle();
  });

  testWidgets('화면을 벗어나거나 앱이 백그라운드로 가면 읽기를 멈춘다', (tester) async {
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    final h = await _pump(tester, active: active);
    await speakCard(tester, h);
    await tester.tap(find.byTooltip(VoiceTranslationCard.playLabel('영어')));
    await tester.pump();
    active.value = false;
    await tester.pump();
    await tester.pump();
    expect(h.tts.isSpeaking, isFalse);

    active.value = true;
    await tester.pump();
    await tester.tap(find.byTooltip(VoiceTranslationCard.playLabel('영어')));
    await tester.pump();
    expect(h.tts.isSpeaking, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(h.tts.isSpeaking, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(h.tts.isSpeaking, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  });

  testWidgets('기기에 그 언어 음성이 없으면 안내하고 버튼을 되돌린다', (tester) async {
    final h = await _pump(tester);
    await speakCard(tester, h);
    await tester.tap(find.byTooltip(VoiceTranslationCard.playLabel('영어')));
    await tester.pump();
    h.tts.end(SpeakResult.languageUnavailable);
    await tester.pumpAndSettle();
    expect(
      find.text(VoicePlaybackNotifier.languageUnavailableMessage),
      findsOneWidget,
    );
    expect(
      find.byTooltip(VoiceTranslationCard.playLabel('영어')),
      findsOneWidget,
    );
  });

  for (final (width, scale) in const [(328.0, 1.0), (288.0, 2.0)]) {
    testWidgets(
      '폭 $width 글자 $scale배: 발음 버튼은 카드 오른쪽 아래에 있고, 긴 모델 이름에서도 넘치지 않는다',
      (tester) async {
        final semantics = tester.ensureSemantics();
        Future<void> pumpCard({required bool playing, String model = 'GPT'}) =>
            tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.lightTheme,
                home: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: SingleChildScrollView(
                    child: Align(
                      child: SizedBox(
                        width: width,
                        child: VoiceTranslationCard(
                          card: VoiceCard(
                            id: 1,
                            sourceCode: 'ko',
                            targetCode: 'en',
                            original: '안녕하세요',
                            translated: 'Hello',
                            status: VoiceCardStatus.completed,
                            usedModel: TranslationModel(
                              id: 'm',
                              name: model,
                              provider: 'p',
                            ),
                          ),
                          playing: playing,
                          onTogglePlay: () {},
                          onRetry: () {},
                          onOpenLanguagePacks: () {},
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );

        await pumpCard(playing: false);
        void expectBottomRight() {
          final cardRect = tester.getRect(find.byType(VoiceTranslationCard));
          final button = tester.getRect(find.byType(IconButton));
          final model = tester.getRect(find.textContaining('번역 모델'));
          expect(button.size, const Size(48, 48));
          // 아이콘 끝이 카드 안쪽 여백(16)에 맞는다.
          expect(cardRect.right - tester.getRect(find.byType(Icon)).right, 16);
          expect(model.right, lessThanOrEqualTo(button.left));
          expect(
            button.top,
            greaterThanOrEqualTo(tester.getRect(find.text('Hello')).bottom),
          );
          expect(button.bottom, lessThanOrEqualTo(cardRect.bottom));
        }

        expectBottomRight();
        expect(find.byType(OutlinedButton), findsNothing);
        expect(find.byIcon(Icons.volume_up), findsOneWidget);
        expect(find.byTooltip('영어 발음 듣기'), findsOneWidget);
        expect(
          tester.getSemantics(find.byType(IconButton)).tooltip,
          '영어 발음 듣기',
        );

        await pumpCard(playing: true, model: '아주 긴 번역 모델 이름 ' * 6);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expectBottomRight();
        expect(find.byIcon(Icons.stop), findsOneWidget);
        expect(find.byTooltip('영어 발음 멈추기'), findsOneWidget);
        semantics.dispose();
      },
    );
  }

  testWidgets('번역 탭 view를 음성으로 바꾸는 상태가 있다', (tester) async {
    final h = await _pump(tester);
    h.container.read(translationTabViewProvider.notifier).openVoice();
    expect(
      h.container.read(translationTabViewProvider),
      TranslationTabView.voice,
    );
  });
}
