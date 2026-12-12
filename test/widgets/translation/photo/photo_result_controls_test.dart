import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/providers/translation/photo_translation_state.dart';
import 'package:tripbler/widgets/translation/photo/photo_result_view.dart';

void main() {
  testWidgets('작은 화면에서 결과 버튼은 하단 양옆에 표시된다', (tester) async {
    var retakes = 0;
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: PhotoResultView(
              state: const PhotoTranslationState(
                status: PhotoTranslationStatus.completed,
              ),
              onRetake: () => retakes++,
              onRetry: () {},
              onToggleOriginal: () {},
            ),
          ),
        ),
      ),
    );
    final retake = find.byTooltip(PhotoResultView.retakeLabel);
    final original = find.byTooltip(PhotoResultView.showOriginalLabel);
    expect(find.text(PhotoResultView.retakeLabel), findsNothing);
    expect(find.text(PhotoResultView.showOriginalLabel), findsNothing);
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(tester.getCenter(retake).dx, lessThan(160));
    expect(tester.getCenter(original).dx, greaterThan(160));
    expect(tester.getCenter(retake).dy, 519);
    expect(tester.getCenter(original).dy, 519);
    await tester.tap(retake);
    expect(retakes, 1);
    expect(tester.takeException(), isNull);
  });
}
