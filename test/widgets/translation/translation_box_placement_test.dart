import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/core/theme/app_theme.dart';
import 'package:tripbler/widgets/translation/translation_box_overlay.dart';

// 번역 상자 배치: 좁고 촘촘한 사진에서 상자끼리·가격과 겹치지 않고 번역을 최대한 많이 보이는지.
void main() {
  Future<void> pumpOverlay(
    WidgetTester tester,
    List<TranslationBox> boxes, {
    List<Rect> obstacles = const [],
    ValueChanged<String>? onBoxTap,
  }) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: const MediaQueryData(size: Size(400, 1000)),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 400,
                child: TranslationBoxOverlay(
                  boxes: boxes,
                  obstacles: obstacles,
                  onBoxTap: onBoxTap,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void expectNoOverlap(List<Rect> boxes, [List<Rect> others = const []]) {
    for (var i = 0; i < boxes.length; i++) {
      for (final other in [...boxes.skip(i + 1), ...others]) {
        final overlap = boxes[i].intersect(other);
        expect(
          overlap.width <= 0 || overlap.height <= 0,
          isTrue,
          reason: '${boxes[i]}와 $other가 겹친다',
        );
      }
    }
  }

  testWidgets('좁은 메뉴판: OCR 영역이 서로 겹쳐도 최종 상자는 겹치지 않고 가격을 가리지 않는다', (
    tester,
  ) async {
    // 줄 영역이 위아래로 4씩 겹치고, 둘째 줄 영역은 오른쪽 가격 열까지 걸친다.
    const prices = [
      Rect.fromLTWH(230, 40, 40, 24),
      Rect.fromLTWH(230, 60, 40, 24),
      Rect.fromLTWH(230, 80, 40, 24),
    ];
    await pumpOverlay(tester, const [
      TranslationBox(Rect.fromLTWH(20, 40, 150, 24), 1, '아메리카노'),
      TranslationBox(Rect.fromLTWH(20, 60, 240, 24), 1, '카페 라떼'),
      TranslationBox(Rect.fromLTWH(20, 80, 150, 24), 1, '시나몬 밀크'),
    ], obstacles: prices);

    expect(tester.takeException(), isNull);
    expect(debugTranslationBoxes, hasLength(3));
    expectNoOverlap(debugTranslationBoxes, prices);
  });

  testWidgets('긴 안내문은 빈 곳까지만 넓히고 말줄임하며, 아래 가격과 이웃 원문을 가리지 않는다', (tester) async {
    const notice = Rect.fromLTWH(20, 200, 160, 18);
    const price = Rect.fromLTWH(20, 250, 60, 18);
    const neighbor = Rect.fromLTWH(200, 200, 80, 18);
    await pumpOverlay(
      tester,
      const [
        TranslationBox(
          notice,
          1,
          '매장 안에서는 음식물 반입이 금지되어 있으며 좌석은 두 시간까지 이용할 수 있습니다. 양해 부탁드립니다.',
        ),
      ],
      obstacles: const [price, neighbor],
    );

    final box = debugTranslationBoxes.single;
    expect(box.height, greaterThan(notice.height));
    expectNoOverlap([box], const [price, neighbor]);
  });

  // 자리가 모자라도 번역은 흰 상자로 보여야 한다: 빈 곳으로 넓힐 때 읽을 수 있는 최소 글자 크기(최소 12의 75%).
  const readable = TranslationBoxOverlay.minFontSize * 0.75;

  // 원문 줄 자리에 맞춰 그릴 때(상자가 그 자리를 넘지 않는다) 줄일 수 있는 가장 작은 글자 크기(최소 12의 50%).
  const tightMin = TranslationBoxOverlay.minFontSize * 0.5;

  testWidgets('너무 좁아도 아이콘으로 바꾸지 않고 읽을 수 있는 크기의 번역 상자를 그리며, 누르면 그 문단을 연다', (
    tester,
  ) async {
    String? tapped;
    // 위·아래·오른쪽이 모두 막힌 좁은 자리.
    const narrow = Rect.fromLTWH(100, 100, 14, 10);
    await pumpOverlay(
      tester,
      const [TranslationBox(narrow, 1, '오렌지 비안코', id: 'p8')],
      obstacles: const [
        Rect.fromLTWH(100, 112, 200, 20),
        Rect.fromLTWH(116, 90, 200, 20),
      ],
      onBoxTap: (id) => tapped = id,
    );

    expect(tester.takeException(), isNull);
    final box = debugTranslationBoxes.single;
    expect(box.overlaps(narrow), isTrue);
    expect(debugTranslationBoxFontSizes.single, greaterThanOrEqualTo(tightMin));

    await tester.tapAt(box.center);
    expect(tapped, 'p8');
  });

  testWidgets('줄이 촘촘한 안내문도 줄마다 번역 상자를 읽을 수 있는 크기로 그리고 가격은 가리지 않는다', (
    tester,
  ) async {
    // 일본어 안내문처럼 높이 11인 줄이 틈 없이 8줄 이어지고, 오른쪽에 가격이 있다.
    const price = Rect.fromLTWH(240, 100, 50, 22);
    final lines = [
      for (var i = 0; i < 8; i++)
        TranslationBox(
          Rect.fromLTWH(20, 100.0 + i * 11, 210, 11),
          1,
          '여러 가게 중에서 이 가게를 골라 주셔서 감사합니다 $i',
          id: 'p$i',
        ),
    ];
    await pumpOverlay(tester, lines, obstacles: const [price]);

    expect(tester.takeException(), isNull);
    expect(debugTranslationBoxes, hasLength(8));
    for (final size in debugTranslationBoxFontSizes) {
      expect(size, greaterThanOrEqualTo(tightMin));
    }
    expectNoOverlap(debugTranslationBoxes, const [price]);
  });

  testWidgets('넘치면 말줄임하기 전에 읽을 수 있는 크기까지 줄여 전문을 보인다', (tester) async {
    // 아래 줄까지 높이 34, 오른쪽은 가격 앞까지 비어 있다. 최소 크기(12)로는 넘치고 더 작게는 들어간다.
    const notice = Rect.fromLTWH(20, 100, 120, 16);
    const below = Rect.fromLTWH(20, 136, 200, 16);
    const price = Rect.fromLTWH(230, 100, 50, 16);
    await pumpOverlay(
      tester,
      const [
        TranslationBox(
          notice,
          1,
          '무슨 일이 있으면 언제든 말씀해 주세요. 먹고 싶은 것이나 마시고 싶은 것이 있으면 편하게 불러 주세요!',
        ),
        TranslationBox(below, 1, '아래'),
      ],
      obstacles: const [price],
    );

    expect(tester.takeException(), isNull);
    expect(debugTranslationBoxTruncated.first, isFalse);
    expect(debugTranslationBoxFontSizes.first, lessThan(12));
    expect(debugTranslationBoxFontSizes.first, greaterThanOrEqualTo(readable));
    expectNoOverlap(debugTranslationBoxes, const [price]);
    expectNoOverlap([debugTranslationBoxes.first], const [below]);
  });

  testWidgets('오른쪽이 비어 있으면 원래 폭의 1.5배보다 넓게 넓혀 한 줄로 보인다', (tester) async {
    // 위아래가 막힌 좁은 줄. 오른쪽은 캔버스 끝까지 비어 있다(넓힐 수 있는 폭은 원래 폭의 2.5배까지).
    const item = Rect.fromLTWH(20, 100, 60, 16);
    await pumpOverlay(tester, const [
      TranslationBox(Rect.fromLTWH(20, 80, 260, 16), 1, '위'),
      TranslationBox(item, 1, '오렌지 비안코 소다 라지'),
      TranslationBox(Rect.fromLTWH(20, 120, 260, 16), 1, '아래'),
    ]);

    final box = debugTranslationBoxes[1];
    expect(box.width, greaterThan(item.width * 1.5));
    expect(debugTranslationBoxTruncated[1], isFalse);
    expectNoOverlap(debugTranslationBoxes);
  });

  testWidgets('줄 높이 8인 아주 촘촘한 줄도 상자끼리 겹치지 않고 줄마다 번역을 보인다', (tester) async {
    const price = Rect.fromLTWH(240, 100, 50, 16);
    final lines = [
      for (var i = 0; i < 10; i++)
        TranslationBox(
          Rect.fromLTWH(20, 100.0 + i * 9, 210, 8),
          1,
          '여러 가게 중에서 이 가게를 골라 주셔서 감사합니다 $i',
          id: 'p$i',
        ),
    ];
    await pumpOverlay(tester, lines, obstacles: const [price]);

    expect(tester.takeException(), isNull);
    expect(debugTranslationBoxes, hasLength(10));
    for (final size in debugTranslationBoxFontSizes) {
      expect(size, greaterThanOrEqualTo(tightMin));
    }
    expectNoOverlap(debugTranslationBoxes, const [price]);
  });

  // 위(가격)·아래(가격)·오른쪽(가격 또는 먼저 그린 상자)이 모두 붙은, 글자 두 자보다 좁은 자리.
  const narrow = Rect.fromLTWH(100, 100, 14, 10);
  const above = Rect.fromLTWH(90, 84, 200, 14);
  const below = Rect.fromLTWH(90, 112, 200, 20);
  const rightPrice = Rect.fromLTWH(116, 98, 40, 14);

  testWidgets('좁은 자리 오른쪽에 가격·먼저 그린 상자가 붙어 있어도 상자가 그 위로 넓어지지 않는다', (
    tester,
  ) async {
    await pumpOverlay(
      tester,
      const [
        TranslationBox(Rect.fromLTWH(160, 98, 80, 14), 1, '옆'),
        TranslationBox(narrow, 1, '오렌지 비안코', id: 'p8'),
      ],
      obstacles: const [above, below, rightPrice],
    );

    expect(tester.takeException(), isNull);
    expect(debugTranslationBoxes, hasLength(2));
    final box = debugTranslationBoxes[1];
    expect(narrow.inflate(1).contains(box.topLeft), isTrue);
    expect(narrow.inflate(1).contains(box.bottomRight), isTrue);
    expect(debugTranslationBoxFontSizes[1], greaterThanOrEqualTo(tightMin));
    expectNoOverlap(debugTranslationBoxes, const [above, below, rightPrice]);
  });

  testWidgets('대체 번역 표시가 붙은 좁은 상자도 원문 줄 자리를 넘지 않는다', (tester) async {
    await pumpOverlay(
      tester,
      const [TranslationBox(narrow, 1, '오렌지 비안코', fallback: true)],
      obstacles: const [above, below, rightPrice],
    );

    expect(tester.takeException(), isNull);
    final box = debugTranslationBoxes.single;
    expect(narrow.inflate(1).contains(box.topLeft), isTrue);
    expect(narrow.inflate(1).contains(box.bottomRight), isTrue);
    expectNoOverlap([box], const [above, below, rightPrice]);
  });

  testWidgets('원문 줄 자리가 먼저 그린 상자와 가격에 모두 덮이면 그 번역 상자는 그리지 않는다', (tester) async {
    // 같은 자리에 겹친 두 원문. 왼쪽 절반은 첫 번역 상자가, 오른쪽 절반은 가격이 차지한다.
    const line = Rect.fromLTWH(20, 100, 200, 20);
    const price = Rect.fromLTWH(122, 95, 110, 30);
    await pumpOverlay(
      tester,
      const [
        TranslationBox(line, 1, '라멘', id: 'a'),
        TranslationBox(line, 1, '교자', id: 'b'),
      ],
      obstacles: const [price],
    );

    expect(tester.takeException(), isNull);
    expect(debugTranslationBoxes, hasLength(1));
    expectNoOverlap(debugTranslationBoxes, const [price]);
  });

  testWidgets('줄 높이 6인 촘촘한 줄 10개도 상자끼리·가격과 겹치지 않는다', (tester) async {
    const price = Rect.fromLTWH(240, 100, 50, 16);
    final lines = [
      for (var i = 0; i < 10; i++)
        TranslationBox(
          Rect.fromLTWH(20, 100.0 + i * 6, 210, 6),
          1,
          '여러 가게 중에서 이 가게를 골라 주셔서 감사합니다 $i',
          id: 'p$i',
        ),
    ];
    await pumpOverlay(tester, lines, obstacles: const [price]);

    expect(tester.takeException(), isNull);
    expect(debugTranslationBoxes, hasLength(10));
    for (final size in debugTranslationBoxFontSizes) {
      expect(size, greaterThanOrEqualTo(tightMin));
    }
    expectNoOverlap(debugTranslationBoxes, const [price]);
  });

  testWidgets('오른쪽이 끝까지 비어 있어도 원래 폭의 2.5배보다 넓히지 않는다', (tester) async {
    // 위아래가 막힌 좁은 줄. 바탕 영역은 원문 영역보다 양옆으로 1씩 넓다.
    const item = Rect.fromLTWH(20, 100, 60, 16);
    await pumpOverlay(tester, const [
      TranslationBox(Rect.fromLTWH(20, 80, 260, 16), 1, '위'),
      TranslationBox(item, 1, '아주 길게 늘어진 번역 문장이 원문 영역에 도저히 들어가지 않는 경우를 확인합니다'),
      TranslationBox(Rect.fromLTWH(20, 120, 260, 16), 1, '아래'),
    ]);

    expect(tester.takeException(), isNull);
    final box = debugTranslationBoxes[1];
    expect(box.width, lessThanOrEqualTo((item.width + 2) * 2.5 + 0.01));
    expectNoOverlap(debugTranslationBoxes);
  });
}
