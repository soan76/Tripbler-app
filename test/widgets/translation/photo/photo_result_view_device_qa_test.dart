import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/core/theme/app_theme.dart';
import 'package:tripbler/domain/translation/photo_paragraphs.dart';
import 'package:tripbler/models/translation/photo_translation_result.dart';
import 'package:tripbler/providers/translation/photo_translation_state.dart';
import 'package:tripbler/services/photo_normalizer.dart';
import 'package:tripbler/widgets/translation/photo/paragraph_detail_sheet.dart';
import 'package:tripbler/widgets/translation/photo/photo_result_view.dart';
import 'package:tripbler/widgets/translation/translation_box_overlay.dart';

// 검수용: 기기 읽기 + 글자 번역 결과(deviceText)를 흰 상자로 보여 줄 때 "대체 번역" 표시가 붙지 않는지,
// 응답이 비었을 때 빠진 문단 안내가 나오는지, 보호한 가격 영역을 상자가 가리지 않는지.
// 가격 문단은 글자와 함께 둔다(번역문이 가격뿐이면 상자를 그리지 않는다: photo_result_price_box_test.dart).
void main() {
  const photo = NormalizedPhoto(path: 'tmp/p.jpg', width: 1000, height: 1500);
  const paragraphs = [
    OcrParagraph(
      id: 'p1',
      text: '醤油ラーメン',
      box: Rect.fromLTWH(100, 100, 600, 120),
    ),
    OcrParagraph(
      id: 'p2',
      text: '大盛り 980円',
      box: Rect.fromLTWH(100, 700, 400, 120),
    ),
  ];

  PhotoTranslationState state(List<TranslatedParagraph> results) =>
      PhotoTranslationState(
        status: PhotoTranslationStatus.completed,
        photo: photo,
        paragraphs: paragraphs,
        result: PhotoTranslationResult(
          sourceLanguageCode: 'ja',
          targetLanguageCode: 'ko',
          paragraphs: results,
        ),
      );

  Future<void> pump(WidgetTester tester, PhotoTranslationState s) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: PhotoResultView(
            state: s,
            onRetake: () {},
            onRetry: () {},
            onToggleOriginal: () {},
          ),
        ),
      ),
    );
    await tester.pump();
  }

  final deviceResults = [
    const TranslatedParagraph(
      id: 'p1',
      original: '醤油ラーメン',
      translated: '간장 라멘',
      uncertain: false,
      source: PhotoTranslationSource.deviceText,
      pronunciation: '쇼유 라멘',
    ),
    TranslatedParagraph(
      id: 'p2',
      original: '大盛り 980円',
      translated: '곱빼기 980엔',
      uncertain: false,
      source: PhotoTranslationSource.deviceText,
      prices: [
        PhotoPrice(
          text: '980円',
          amount: 980,
          currency: 'JPY',
          confirmed: true,
          krwAmount: 9310,
          krwRate: 9.5,
          rateFetchedAt: DateTime(2026, 11, 27),
        ),
      ],
    ),
  ];

  testWidgets('deviceText 결과는 문단 ID대로 상자를 그리고 대체 번역 표시가 없다', (tester) async {
    await pump(tester, state(deviceResults));

    final overlay = tester.widget<TranslationBoxOverlay>(
      find.byType(TranslationBoxOverlay),
    );
    expect(overlay.boxes.map((b) => (b.id, b.translated)), [
      ('p1', '간장 라멘'),
      ('p2', '곱빼기 980엔'),
    ]);
    expect(overlay.boxes.every((b) => !b.fallback && !b.uncertain), isTrue);
    expect(find.text(PhotoResultView.fallbackNotice), findsNothing);
    expect(find.textContaining('번역하지 못한 문단'), findsNothing);
    expect(find.text(PhotoResultView.omittedNotice), findsNothing);
  });

  testWidgets('deviceText 상자를 누르면 발음·원화가 보이고 대체 이유는 없다', (tester) async {
    await pump(tester, state(deviceResults));
    final overlayBox = tester.renderObject<RenderBox>(
      find.byType(TranslationBoxOverlay),
    );

    await tester.tapAt(
      overlayBox.localToGlobal(debugTranslationBoxes[1].center),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ParagraphDetailSheet), findsOneWidget);
    expect(find.textContaining('9,310원'), findsOneWidget);
    expect(find.text(ParagraphDetailSheet.fallbackReason), findsNothing);
    expect(find.text(ParagraphDetailSheet.unconfirmedPriceLabel), findsNothing);
  });

  testWidgets('번역 응답이 비면 상자 없이 번역하지 못한 문단 2개를 알린다', (tester) async {
    await pump(tester, state(const []));

    // debugTranslationBoxes는 앞 테스트 값이 남는 전역이라 위젯이 받은 상자 목록으로 본다.
    final overlay = tester.widget<TranslationBoxOverlay>(
      find.byType(TranslationBoxOverlay),
    );
    expect(overlay.boxes, isEmpty);
    expect(find.text(PhotoResultView.missingNotice(2)), findsOneWidget);
  });

  testWidgets('번역 상자가 있어도 보호한 가격 영역은 그리지 않는다', (tester) async {
    final s = state(
      deviceResults,
    ).copyWith(protectedRegions: const [Rect.fromLTWH(500, 1000, 100, 100)]);
    await pump(tester, s);

    final overlay = find.byType(TranslationBoxOverlay);
    final clip = find
        .ancestor(of: overlay, matching: find.byType(ClipPath))
        .first;
    final size = tester.getSize(clip);
    final path = tester.widget<ClipPath>(clip).clipper!.getClip(size);
    final scale = size.width / photo.width;
    expect(path.contains(Offset(550 * scale, 1050 * scale)), isFalse);
    expect(path.contains(Offset(250 * scale, 350 * scale)), isTrue);
  });
}
