import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/translation/photo_paragraphs.dart';
import 'package:tripbler/models/translation/photo_translation_result.dart';
import 'package:tripbler/providers/translation/photo_translation_state.dart';
import 'package:tripbler/services/photo_normalizer.dart';
import 'package:tripbler/widgets/translation/photo/paragraph_detail_sheet.dart';
import 'package:tripbler/widgets/translation/photo/photo_result_view.dart';

// 결과 화면의 원문 언어 표시와, 상세 시트로 넘기는 원문 언어.
void main() {
  PhotoTranslationState state({
    required String selected,
    required String resolved,
    List<Rect> protectedRegions = const [],
  }) {
    return PhotoTranslationState(
      status: PhotoTranslationStatus.completed,
      sourceLanguageCode: selected,
      photo: const NormalizedPhoto(
        path: 'tmp/p.jpg',
        width: 1000,
        height: 1500,
      ),
      protectedRegions: protectedRegions,
      paragraphs: const [
        OcrParagraph(
          id: 'p1',
          text: 'LATTE',
          box: Rect.fromLTWH(100, 300, 400, 100),
        ),
      ],
      result: PhotoTranslationResult(
        sourceLanguageCode: resolved,
        targetLanguageCode: 'ko',
        paragraphs: const [
          TranslatedParagraph(
            id: 'p1',
            original: 'LATTE 4.0',
            translated: '라떼',
            uncertain: false,
            source: PhotoTranslationSource.ai,
            prices: [
              PhotoPrice(
                text: '4.0',
                amount: 4,
                currency: null,
                confirmed: false,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> pump(WidgetTester tester, PhotoTranslationState value) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PhotoResultView(
            state: value,
            onRetake: () {},
            onRetry: () {},
            onToggleOriginal: () {},
          ),
        ),
      ),
    );
  }

  test('선택한 언어, 자동 감지한 언어, 감지 실패를 구분해 적는다', () {
    expect(PhotoResultView.sourceLanguageLabel('en', 'en'), '원문 영어');
    expect(PhotoResultView.sourceLanguageLabel('auto', 'ja'), '원문 일본어 (자동 감지)');
    expect(PhotoResultView.sourceLanguageLabel('auto', 'auto'), '원문 감지 못함');
    expect(PhotoResultView.sourceLanguageLabel('auto', 'fr'), '원문 FR (자동 감지)');
  });

  testWidgets('사용자가 고른 원문 언어를 결과 위에 보여 준다', (tester) async {
    await pump(tester, state(selected: 'en', resolved: 'en'));

    expect(find.text('원문 영어'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('자동 감지에 실패하면 감지 못함으로 보여 준다', (tester) async {
    await pump(tester, state(selected: 'auto', resolved: 'auto'));

    expect(find.text('원문 감지 못함'), findsOneWidget);
  });

  testWidgets('감지한 언어로 상세 시트의 가격 통화를 추정한다', (tester) async {
    await pump(tester, state(selected: 'auto', resolved: 'en'));
    expect(find.text('원문 영어 (자동 감지)'), findsOneWidget);

    // 번역 상자를 눌러 상세 시트를 연다(상자 가운데).
    final photo = tester.getRect(find.byType(Image));
    final fit = photo.width / 1000;
    await tester.tapAt(photo.topLeft + Offset(300 * fit, 350 * fit));
    await tester.pumpAndSettle();

    expect(find.byType(ParagraphDetailSheet), findsOneWidget);
    expect(find.text('4달러 (USD 추정)'), findsOneWidget);
  });

  testWidgets('사진 위 가격 영역은 번역 상자로 덮지 않는다', (tester) async {
    const priceRegion = Rect.fromLTWH(700, 300, 120, 100);
    await pump(
      tester,
      state(selected: 'en', resolved: 'en', protectedRegions: [priceRegion]),
    );

    // 가격 영역은 그대로 남고, 사진 위에는 통화 글자를 그리지 않는다.
    expect(find.textContaining('달러'), findsNothing);
    expect(find.textContaining('USD'), findsNothing);
  });
}
