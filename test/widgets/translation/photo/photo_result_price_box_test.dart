import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/translation/photo_paragraphs.dart';
import 'package:tripbler/models/translation/photo_translation_result.dart';
import 'package:tripbler/providers/translation/photo_translation_state.dart';
import 'package:tripbler/services/photo_normalizer.dart';
import 'package:tripbler/widgets/translation/translation_box_overlay.dart';
import 'package:tripbler/widgets/translation/photo/paragraph_detail_sheet.dart';
import 'package:tripbler/widgets/translation/photo/photo_result_view.dart';

// 번역문이 숫자·가격뿐인 문단은 상자를 그리지 않고 사진의 원래 가격을 보여 준다.
void main() {
  // 사진 1000×1500. 아메리카노 줄의 가격은 OCR이 `4:0`으로 읽어 문단으로 보냈고 `1.0`으로 돌아왔다.
  const americano = Rect.fromLTWH(100, 300, 400, 100);
  const americanoPrice = Rect.fromLTWH(700, 300, 120, 100);
  // 라떼 줄은 이름 상자가 가격(서버에 보내지 않은 보호 영역)까지 넓게 잡혔다.
  const latte = Rect.fromLTWH(100, 450, 760, 100);
  const lattePrice = Rect.fromLTWH(700, 450, 120, 100);
  const latteSize = Rect.fromLTWH(100, 600, 400, 100);

  TranslatedParagraph translated(
    String id,
    String original,
    String text, {
    List<PhotoPrice> prices = const [],
  }) => TranslatedParagraph(
    id: id,
    original: original,
    translated: text,
    uncertain: false,
    source: PhotoTranslationSource.ai,
    prices: prices,
  );

  PhotoTranslationState state() => PhotoTranslationState(
    status: PhotoTranslationStatus.completed,
    sourceLanguageCode: 'en',
    photo: const NormalizedPhoto(path: 'tmp/p.jpg', width: 1000, height: 1500),
    protectedRegions: const [lattePrice],
    paragraphs: const [
      OcrParagraph(id: 'p1', text: 'AMERICANO', box: americano),
      OcrParagraph(id: 'p2', text: '4:0', box: americanoPrice),
      OcrParagraph(id: 'p3', text: 'CAFE LATTE', box: latte),
      OcrParagraph(id: 'p4', text: 'LATTE 8 OZ', box: latteSize),
    ],
    result: PhotoTranslationResult(
      sourceLanguageCode: 'en',
      targetLanguageCode: 'ko',
      paragraphs: [
        translated('p1', 'AMERICANO', '아메리카노'),
        translated('p2', '4:0', '1.0'),
        translated('p3', 'CAFE LATTE', '카페 라떼'),
        translated(
          'p4',
          'LATTE 8 OZ 4.5',
          '라떼 8온스',
          prices: const [
            PhotoPrice(
              text: '4.5',
              amount: 4.5,
              currency: null,
              confirmed: false,
            ),
          ],
        ),
      ],
    ),
  );

  Future<double> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PhotoResultView(
            state: state(),
            onRetake: () {},
            onRetry: () {},
            onToggleOriginal: () {},
          ),
        ),
      ),
    );
    return tester.getRect(find.byType(Image)).width / 1000;
  }

  test('숫자·가격뿐인 번역문과 글자가 있는 번역문을 나눈다', () {
    for (final text in [
      '1.0',
      '4.0',
      r'$4.0',
      '¥500',
      '500円',
      '500엔',
      '4,000원',
      '12 USD',
      '4달러',
      '(4.5)',
    ]) {
      expect(
        PhotoResultView.isPriceOnlyTranslation(text),
        isTrue,
        reason: text,
      );
    }
    for (final text in ['라떼 8온스', '8온스', '아메리카노', '영업 7:00-16:00', '']) {
      expect(
        PhotoResultView.isPriceOnlyTranslation(text),
        isFalse,
        reason: text,
      );
    }
  });

  testWidgets('아메리카노 가격 4.0을 1.0 상자로 덮지 않는다', (tester) async {
    await pump(tester);

    final overlay = tester.widget<TranslationBoxOverlay>(
      find.byType(TranslationBoxOverlay),
    );
    expect(overlay.boxes.map((box) => box.id), ['p1', 'p3', 'p4']);
    expect(overlay.boxes.map((box) => box.translated), isNot(contains('1.0')));
    // 글자와 숫자가 함께 있는 번역은 그대로 그린다.
    expect(overlay.boxes.map((box) => box.translated), contains('라떼 8온스'));
  });

  testWidgets('이웃 상자도 사진의 원래 가격을 가리지 않는다', (tester) async {
    final fit = await pump(tester);

    final clip = tester.widget<ClipPath>(
      find.ancestor(
        of: find.byType(TranslationBoxOverlay),
        matching: find.byType(ClipPath),
      ),
    );
    final size = tester.getSize(find.byType(TranslationBoxOverlay));
    final visible = clip.clipper!.getClip(size);
    Offset scaled(Offset point) => point * fit;

    // 상자를 뺀 아메리카노 가격과, 라떼 상자에 걸친 보호 가격은 잘려 사진이 보인다.
    expect(visible.contains(scaled(americanoPrice.center)), isFalse);
    expect(visible.contains(scaled(lattePrice.center)), isFalse);
    // 가격 밖의 번역 상자 자리는 그대로 보인다.
    expect(visible.contains(scaled(americano.center)), isTrue);
    expect(visible.contains(scaled(const Offset(300, 500))), isTrue);
    expect(visible.contains(scaled(latteSize.center)), isTrue);
  });

  testWidgets('글자가 있는 번역의 상세 화면은 통화 표시를 유지한다', (tester) async {
    final fit = await pump(tester);
    final photo = tester.getRect(find.byType(Image));

    await tester.tapAt(photo.topLeft + latteSize.center * fit);
    await tester.pumpAndSettle();

    expect(find.byType(ParagraphDetailSheet), findsOneWidget);
    expect(find.text('4.5달러 (USD 추정)'), findsOneWidget);
  });

  testWidgets('번역이 오지 않은 이웃 원문과 가격은 상자가 가리지 않는다', (tester) async {
    // p1 상자는 넘치면 오른쪽으로 넓어지려 하지만, 오른쪽에 번역이 오지 않은 원문(p2)과 가격이 있다.
    const name = Rect.fromLTWH(100, 300, 200, 60);
    const missing = Rect.fromLTWH(320, 300, 200, 60);
    const price = Rect.fromLTWH(540, 300, 100, 60);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PhotoResultView(
            state: PhotoTranslationState(
              status: PhotoTranslationStatus.completed,
              sourceLanguageCode: 'en',
              photo: const NormalizedPhoto(
                path: 'tmp/p.jpg',
                width: 1000,
                height: 1500,
              ),
              protectedRegions: const [price],
              paragraphs: const [
                OcrParagraph(id: 'p1', text: 'SEASONAL', box: name),
                OcrParagraph(id: 'p2', text: 'DRINK', box: missing),
              ],
              result: PhotoTranslationResult(
                sourceLanguageCode: 'en',
                targetLanguageCode: 'ko',
                paragraphs: [
                  translated(
                    'p1',
                    'SEASONAL',
                    '계절 한정 메뉴로 매일 바뀌는 특별 음료와 디저트 세트입니다',
                  ),
                ],
              ),
            ),
            onRetake: () {},
            onRetry: () {},
            onToggleOriginal: () {},
          ),
        ),
      ),
    );
    final fit = tester.getRect(find.byType(Image)).width / 1000;
    Rect scaled(Rect rect) => Rect.fromLTRB(
      rect.left * fit,
      rect.top * fit,
      rect.right * fit,
      rect.bottom * fit,
    );

    expect(debugTranslationBoxes, isNotEmpty);
    for (final box in debugTranslationBoxes) {
      for (final keep in [scaled(missing), scaled(price)]) {
        final overlap = box.intersect(keep);
        expect(overlap.width <= 0 || overlap.height <= 0, isTrue);
      }
    }
  });

  testWidgets('줄이 촘촘한 안내문도 번역 상자가 바로 보이고, 가격은 가리지 않으며, 누르면 전문을 보여 준다', (
    tester,
  ) async {
    const full = '여러 가게 중에서 「시루시바」를 골라 주셔서 감사합니다. 무슨 일이 있으면 언제든 말씀해 주세요!';
    const price = Rect.fromLTWH(760, 300, 140, 30);
    // 사진 좌표에서 높이 30인 줄이 틈 없이 이어진다(화면 배율 0.4에서 줄 높이 12).
    final paragraphs = [
      for (var i = 0; i < 6; i++)
        OcrParagraph(
          id: 'p${i + 1}',
          text: '色々とあると思いますが $i',
          box: Rect.fromLTWH(100, 300.0 + i * 30, 650, 30),
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PhotoResultView(
            state: PhotoTranslationState(
              status: PhotoTranslationStatus.completed,
              sourceLanguageCode: 'ja',
              photo: const NormalizedPhoto(
                path: 'tmp/p.jpg',
                width: 1000,
                height: 1500,
              ),
              protectedRegions: const [price],
              paragraphs: paragraphs,
              result: PhotoTranslationResult(
                sourceLanguageCode: 'ja',
                targetLanguageCode: 'ko',
                paragraphs: [
                  for (final paragraph in paragraphs)
                    translated(paragraph.id, paragraph.text, full),
                ],
              ),
            ),
            onRetake: () {},
            onRetry: () {},
            onToggleOriginal: () {},
          ),
        ),
      ),
    );

    // 모든 줄에 번역 상자가 있고, 아이콘으로 바뀐 줄이 없다.
    final overlay = tester.widget<TranslationBoxOverlay>(
      find.byType(TranslationBoxOverlay),
    );
    expect(overlay.boxes, hasLength(6));
    expect(debugTranslationBoxes, hasLength(6));
    // 원문 줄 자리에 맞춰 그린 상자는 그 자리를 넘지 않도록 최소 크기의 50%까지 줄일 수 있다.
    for (final size in debugTranslationBoxFontSizes) {
      expect(
        size,
        greaterThanOrEqualTo(TranslationBoxOverlay.minFontSize * 0.5),
      );
    }

    // 가격은 상자 레이어에서 잘려 사진이 보인다.
    final fit = tester.getRect(find.byType(Image)).width / 1000;
    final clip = tester.widget<ClipPath>(
      find.ancestor(
        of: find.byType(TranslationBoxOverlay),
        matching: find.byType(ClipPath),
      ),
    );
    final visible = clip.clipper!.getClip(
      tester.getSize(find.byType(TranslationBoxOverlay)),
    );
    expect(visible.contains(price.center * fit), isFalse);

    // 상자를 누르면 상세 화면에서 번역 전문을 본다.
    final origin = tester.getTopLeft(find.byType(TranslationBoxOverlay));
    await tester.tapAt(origin + debugTranslationBoxes[2].center);
    await tester.pumpAndSettle();
    expect(find.byType(ParagraphDetailSheet), findsOneWidget);
    expect(find.text(full), findsOneWidget);
  });
}
