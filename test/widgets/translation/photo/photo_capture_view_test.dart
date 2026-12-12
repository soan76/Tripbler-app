import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/core/theme/app_theme.dart';
import 'package:tripbler/providers/translation/translation_provider.dart'
    show TranslationState;
import 'package:tripbler/widgets/translation/photo/photo_capture_view.dart';

// 촬영 화면 배치: 작은 화면·큰 글자·다크 모드에서 넘치지 않고, 촬영 중·플래시 상태가 구분된다.
void main() {
  final languages = const TranslationState().languages;

  Future<void> pumpView(
    WidgetTester tester, {
    bool isCapturing = false,
    bool isFlashOn = false,
    ThemeMode themeMode = ThemeMode.light,
    double zoomLevel = 1,
    bool canZoom = false,
    ValueChanged<double>? onZoomChanged,
    VoidCallback? onZoomReset,
  }) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: themeMode,
        home: Scaffold(
          body: PhotoCaptureView(
            cameraController: null,
            isCameraReady: true,
            isFlashOn: isFlashOn,
            isCapturing: isCapturing,
            sourceLanguageCode: 'auto',
            targetLanguageCode: 'ko',
            languages: languages,
            onSourceLanguageChanged: (_) {},
            onTargetLanguageChanged: (_) {},
            onToggleFlash: () {},
            onCapture: () {},
            onPickFromGallery: () {},
            zoomLevel: AlwaysStoppedAnimation<double>(zoomLevel),
            canZoom: canZoom,
            onZoomChanged: onZoomChanged,
            onZoomReset: onZoomReset,
          ),
        ),
      ),
    );
  }

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('320폭·글자 배율 2에서 넘치지 않는다 ($mode)', (tester) async {
      await pumpView(tester, themeMode: mode);

      expect(tester.takeException(), isNull);
      expect(find.text(PhotoCaptureView.brand), findsOneWidget);
      expect(find.byTooltip(PhotoCaptureView.shutterTooltip), findsOneWidget);
      // 촬영 안내·전송 안내 문구는 2026-11-27 사용자 요청으로 없앴다.
      expect(find.textContaining('전송'), findsNothing);
      expect(find.textContaining('촬영해요'), findsNothing);
    });
  }

  testWidgets('촬영 중이면 셔터 자리에 진행 표시를 두고 누를 수 없다', (tester) async {
    await pumpView(tester, isCapturing: true);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final shutter = tester.widget<IconButton>(
      find.ancestor(
        of: find.byType(CircularProgressIndicator),
        matching: find.byType(IconButton),
      ),
    );
    expect(shutter.onPressed, isNull);
  });

  testWidgets('플래시가 켜져 있으면 선택된 상태로 끄기 안내를 보인다', (tester) async {
    await pumpView(tester, isFlashOn: true);

    expect(find.byTooltip(PhotoCaptureView.flashOffTooltip), findsOneWidget);
    expect(find.byIcon(Icons.flash_on), findsOneWidget);
  });

  test('배율 표시는 소수 첫째 자리까지, 정수면 소수점 없이 보인다', () {
    expect(PhotoCaptureView.zoomLabel(1), '1×');
    expect(PhotoCaptureView.zoomLabel(0.6), '0.6×');
    expect(PhotoCaptureView.zoomLabel(2.46), '2.5×');
    expect(PhotoCaptureView.zoomLabel(9.97), '10×');
  });

  testWidgets('줌을 쓸 수 없으면 배율 표시가 없다', (tester) async {
    await pumpView(tester);

    expect(find.byTooltip(PhotoCaptureView.zoomResetTooltip), findsNothing);
  });

  testWidgets('두 손가락으로 벌리면 시작 배율에 벌린 비율을 곱해 알리고, 배율을 누르면 기본값으로', (
    tester,
  ) async {
    final changes = <double>[];
    var resets = 0;
    await pumpView(
      tester,
      zoomLevel: 2,
      canZoom: true,
      onZoomChanged: changes.add,
      onZoomReset: () => resets++,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('2×'), findsOneWidget);

    // 화면 가운데에서 두 손가락 사이를 40 → 80으로 벌린다(2배).
    final first = await tester.startGesture(const Offset(140, 250));
    final second = await tester.startGesture(const Offset(180, 250));
    await tester.pump();
    await first.moveTo(const Offset(120, 250));
    await second.moveTo(const Offset(200, 250));
    await tester.pump();
    await first.up();
    await second.up();
    await tester.pump();

    expect(changes, isNotEmpty);
    expect(changes.last, closeTo(4, 0.05));

    // 한 손가락 끌기는 줌이 아니다.
    changes.clear();
    await tester.dragFrom(const Offset(160, 250), const Offset(0, 60));
    await tester.pump();
    expect(changes, isEmpty);

    await tester.tap(find.text('2×'));
    expect(resets, 1);
  });

  testWidgets('촬영 중에는 줌도 배율 되돌리기도 막는다', (tester) async {
    final changes = <double>[];
    var resets = 0;
    await pumpView(
      tester,
      isCapturing: true,
      canZoom: true,
      onZoomChanged: changes.add,
      onZoomReset: () => resets++,
    );

    final first = await tester.startGesture(const Offset(140, 250));
    final second = await tester.startGesture(const Offset(180, 250));
    await first.moveTo(const Offset(120, 250));
    await second.moveTo(const Offset(200, 250));
    await first.up();
    await second.up();
    await tester.tap(find.text('1×'), warnIfMissed: false);
    await tester.pump();

    expect(changes, isEmpty);
    expect(resets, 0);
  });

  testWidgets('배율 표시는 평소에 숨어 있다가 줌하면 보이고, 줌이 끝나고 2초 뒤 사라진다', (tester) async {
    var resets = 0;
    await pumpView(
      tester,
      zoomLevel: 2,
      canZoom: true,
      onZoomChanged: (_) {},
      onZoomReset: () => resets++,
    );
    bool badgeShown() =>
        tester
            .widget<AnimatedOpacity>(
              find.ancestor(
                of: find.text('2×'),
                matching: find.byType(AnimatedOpacity),
              ),
            )
            .opacity ==
        1;

    expect(badgeShown(), isFalse);
    // 숨어 있을 때는 눌러도 배율이 바뀌지 않고, 낭독기도 읽지 않는다.
    await tester.tap(find.text('2×'), warnIfMissed: false);
    expect(resets, 0);
    expect(find.bySemanticsLabel(RegExp('카메라 배율')), findsNothing);

    // 한 손가락 끌기로는 나오지 않는다.
    await tester.dragFrom(const Offset(160, 250), const Offset(0, 60));
    await tester.pump();
    expect(badgeShown(), isFalse);

    final first = await tester.startGesture(const Offset(140, 250));
    final second = await tester.startGesture(const Offset(180, 250));
    await first.moveTo(const Offset(120, 250));
    await second.moveTo(const Offset(200, 250));
    await tester.pump();
    expect(badgeShown(), isTrue);

    // 2초는 줌이 끝난 때부터 센다.
    await tester.pump(const Duration(milliseconds: 1500));
    await first.up();
    await second.up();
    await tester.pump(const Duration(milliseconds: 1900));
    expect(badgeShown(), isTrue);

    // 눌러 되돌리면 그때부터 다시 2초 보인다.
    await tester.tap(find.text('2×'));
    expect(resets, 1);
    await tester.pump(const Duration(milliseconds: 1900));
    expect(badgeShown(), isTrue);
    await tester.pump(const Duration(milliseconds: 200));
    expect(badgeShown(), isFalse);
  });
}
