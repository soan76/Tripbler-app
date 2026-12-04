import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/duty_free/receipt_parser.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/screens/duty_free_screen.dart';
import 'package:tripbler/screens/receipt_review_screen.dart';

import '../helpers/duty_free_screen_harness.dart';

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  testWidgets('구매가 없으면 빈 상태와 남은 한도 전체, 법령 확인일·환율 기준 표시', (tester) async {
    await pumpDutyFree(tester);
    expect(find.text(DutyFreeScreen.emptyMessage), findsOneWidget);
    expect(find.text('남은 한도 \$800'), findsOneWidget);
    expect(find.textContaining('대한민국 기준 · 법령 확인 2026-12-04'), findsOneWidget);
    expect(find.textContaining('참고용, 세관 환율과 다를 수 있음'), findsOneWidget);
    expect(find.textContaining('1990년생'), findsOneWidget);
    expect(find.textContaining('대한민국 입국 기준'), findsOneWidget);
    expect(find.textContaining('일본 여행'), findsOneWidget);
    expect(find.textContaining('세관 신고'), findsNothing);
    expect(_key('duty-free-end-trip'), findsOneWidget);
  });

  testWidgets('직접 입력으로 추가하면 목록과 한도가 바뀌고, 넘으면 신고 안내와 예상 세금', (tester) async {
    final storage = await pumpDutyFree(tester);
    await tester.tap(_key('duty-free-add'));
    await tester.pumpAndSettle();

    await tester.tap(_key('duty-free-save'));
    await tester.pumpAndSettle();
    expect(find.text('상품명을 입력해 주세요'), findsOneWidget);

    await tester.enterText(_key('duty-free-name'), '손목시계');
    await tester.enterText(_key('duty-free-amount'), '900');
    await tester.tap(_key('duty-free-currency'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD').last);
    await tester.pumpAndSettle();
    expect(find.text('≈ \$900'), findsOneWidget);
    await tester.tap(_key('duty-free-save'));
    await tester.pumpAndSettle();

    expect(storage.stored.items.single.name, '손목시계');
    expect(find.text('한도 초과 \$100'), findsOneWidget);
    expect(find.text('입국할 때 세관 신고가 필요할 수 있어요'), findsOneWidget);
    expect(find.textContaining('일반 물품 한도 초과'), findsOneWidget);

    await tester.ensureVisible(_key('duty-free-tax-toggle'));
    await tester.tap(_key('duty-free-tax-toggle'));
    await tester.pumpAndSettle();
    expect(find.text('예상 세금'), findsOneWidget);
    // 초과 \$100 × 1,390원 = ₩139,000 → 15% ₩20,850 − 감면 30% ₩6,255.
    expect(find.text('₩14,595'), findsOneWidget);
  });

  testWidgets('수정 카드에서 삭제하면 확인 뒤 지운다', (tester) async {
    final storage = await pumpDutyFree(
      tester,
      items: [dutyFreeItem('a', name: '가방')],
    );
    await tester.tap(find.text('가방'));
    await tester.pumpAndSettle();
    expect(find.text('물건 수정'), findsOneWidget);

    await tester.tap(_key('duty-free-delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('일반 물품 한도 계산에서 빠져요'), findsOneWidget);
    await tester.tap(find.text('삭제').last);
    await tester.pumpAndSettle();
    expect(storage.stored.items, isEmpty);
    expect(find.text(DutyFreeScreen.emptyMessage), findsOneWidget);
  });

  testWidgets('출생 연도로 나이 기준에 못 미치면 주류·담배는 면세 안 됨', (tester) async {
    final storage = await pumpDutyFree(
      tester,
      items: [
        dutyFreeItem(
          'a',
          category: DutyFreeCategory.tobacco,
          volume: 20,
          tobaccoType: 'CIGARETTE',
        ),
      ],
    );
    await tester.tap(_key('duty-free-basis-change'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('duty-free-birth-year'), '2010');
    await tester.ensureVisible(_key('duty-free-travel-save'));
    await tester.tap(_key('duty-free-travel-save'));
    await tester.pumpAndSettle();
    expect(storage.stored.birthYear, 2010);
    expect(find.textContaining('2010년생'), findsOneWidget);
    expect(find.textContaining('담배 기준 초과'), findsOneWidget);
  });

  testWidgets('출생 연도가 없으면 주류·담배를 이내로 보이지 않고 판정 불가로 알린다', (tester) async {
    await pumpDutyFree(
      tester,
      birthYear: null,
      legacyAdult: true,
      items: [
        dutyFreeItem('a', category: DutyFreeCategory.liquor, volume: 0.7),
      ],
    );
    expect(find.textContaining('출생 연도 확인 필요'), findsOneWidget);
    expect(_key('duty-free-unknown-notice'), findsOneWidget);
    expect(find.textContaining('세관 신고가 필요할 수 있어요'), findsNothing);
    expect(find.textContaining('신고 불필요'), findsNothing);
    expect(find.text('판정 불가'), findsWidgets);
  });

  testWidgets('영수증: 불확실한 줄은 처음에 빼고, 같은 영수증을 다시 넣으면 경고', (tester) async {
    final storage = await pumpDutyFree(tester);
    await tester.tap(_key('duty-free-scan'));
    await tester.pumpAndSettle();
    expect(find.text('영수증 확인'), findsOneWidget);
    expect(find.text('목록에 추가 (2)'), findsOneWidget);
    expect(_key('receipt-duplicate'), findsNothing);

    // 합계 한 줄로 바꾸면 한 줄만 넣는다.
    await tester.tap(find.text('합계 한 줄로 넣기'));
    await tester.pumpAndSettle();
    expect(find.text('목록에 추가 (1)'), findsOneWidget);
    await tester.tap(find.text('항목별로 넣기'));
    await tester.pumpAndSettle();

    await tester.tap(_key('receipt-add'));
    await tester.pumpAndSettle();
    expect(storage.stored.items.map((i) => i.name), ['과자 선물 세트', '위스키 700mL']);
    expect(storage.stored.items.last.category, DutyFreeCategory.liquor);
    expect(find.text('영수증에서 2개를 추가했어요'), findsOneWidget);

    await tester.tap(_key('duty-free-scan'));
    await tester.pumpAndSettle();
    expect(_key('receipt-duplicate'), findsOneWidget);
    expect(find.text('그래도 추가 (2)'), findsOneWidget);

    // 불확실한 줄을 골라 넣으면 목록에 확인 필요로 남는다.
    await tester.tap(_key('receipt-line-2'));
    await tester.pumpAndSettle();
    await tester.tap(_key('receipt-add'));
    await tester.pumpAndSettle();
    expect(storage.stored.items.length, 5);
    expect(storage.stored.items.last.needsCheck, isTrue);
    await tester.scrollUntilVisible(
      find.text('확인 필요'),
      200,
      scrollable: find.descendant(
        of: _key('duty-free-list'),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('확인 필요'), findsOneWidget);
  });

  testWidgets('기준을 받지 못하면 계산 대신 다시 시도, 목록은 현지 금액만', (tester) async {
    await pumpDutyFree(
      tester,
      items: [dutyFreeItem('a')],
      rules: FakeDutyFreeRulesService(fail: true),
    );
    expect(find.text(DutyFreeScreen.rulesFailedMessage), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);
    expect(find.textContaining('남은 한도'), findsNothing);
    // 환율은 규칙과 따로 받으므로 목록 환산은 그대로 보인다.
    expect(find.text('≈ \$100'), findsOneWidget);
  });

  testWidgets('환율을 받지 못하면 금액 기준은 판정 불가, 목록은 환산 불가', (tester) async {
    await pumpDutyFree(
      tester,
      items: [dutyFreeItem('a')],
      rates: FakeDutyFreeRatesService(fail: true),
    );
    expect(find.text(DutyFreeScreen.ratesFailedMessage), findsOneWidget);
    expect(find.text('환산 불가'), findsOneWidget);
    expect(find.text('남은 한도 \$800'), findsNothing);
  });

  testWidgets('작은 화면에서도 넘치지 않는다', (tester) async {
    await pumpDutyFree(
      tester,
      size: const Size(320, 640),
      items: [
        dutyFreeItem('a', name: '아주 긴 상품 이름이 들어간 한정판 가죽 가방 세트', amount: 900),
        dutyFreeItem(
          'b',
          category: DutyFreeCategory.liquor,
          quantity: 3,
          volume: 0.7,
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    await tester.tap(_key('duty-free-add'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: _key('duty-free-category'),
        matching: find.text('주류'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('직접 입력: 금액·주류 용량이 0 이하거나 잘못된 값이면 오류를 보이고 저장하지 않는다', (
    tester,
  ) async {
    final storage = await pumpDutyFree(tester);
    await tester.tap(_key('duty-free-add'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('duty-free-name'), '가방');

    for (final bad in ['', '0', 'abc', '1,5', '-3']) {
      await tester.enterText(_key('duty-free-amount'), bad);
      await tester.tap(_key('duty-free-save'));
      await tester.pumpAndSettle();
      expect(find.text('금액을 0보다 큰 숫자로 입력해 주세요'), findsOneWidget, reason: bad);
      expect(storage.stored.items, isEmpty, reason: bad);
    }

    // 주류로 바꾸고 용량을 0으로 두면 용량 오류.
    await tester.enterText(_key('duty-free-amount'), '1,280');
    await tester.tap(
      find.descendant(
        of: _key('duty-free-category'),
        matching: find.text('주류'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(_key('duty-free-volume'), '0');
    await tester.tap(_key('duty-free-save'));
    await tester.pumpAndSettle();
    expect(find.text('0보다 큰 숫자로 입력해 주세요'), findsOneWidget);
    expect(storage.stored.items, isEmpty);

    await tester.enterText(_key('duty-free-volume'), '0.7');
    await tester.tap(_key('duty-free-save'));
    await tester.pumpAndSettle();
    final saved = storage.stored.items.single;
    expect(saved.amount, 1280);
    expect(saved.volume, closeTo(0.7, 1e-9));
  });

  testWidgets('영수증 통화를 읽지 못하면 여행 나라 통화로 고르고 확인하라고 안내한다', (tester) async {
    final storage = await pumpDutyFree(
      tester,
      receipt: ParsedReceipt(
        store: 'Shop',
        date: sampleReceipt.date,
        currency: null,
        total: null,
        lines: const [ReceiptLine(name: '가방', amount: 1000)],
      ),
    );
    await tester.tap(_key('duty-free-scan'));
    await tester.pumpAndSettle();
    final guessed = ReceiptReviewScreen.currencyGuessedMessage('JPY');
    expect(find.text(guessed), findsOneWidget);
    expect(find.text(ReceiptReviewScreen.currencyNeededMessage), findsNothing);
    expect(
      tester.widget<DropdownButton<String>>(_key('receipt-currency')).value,
      'JPY',
    );
    final add = tester.widget<FilledButton>(_key('receipt-add'));
    expect(add.onPressed, isNotNull);

    await tester.tap(_key('receipt-currency'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('KRW').last);
    await tester.pumpAndSettle();
    expect(find.text(guessed), findsNothing);
    await tester.tap(_key('receipt-add'));
    await tester.pumpAndSettle();
    expect(storage.stored.items.single.currency, 'KRW');
  });

  testWidgets('영수증 통화를 읽었으면 안내 없이 바로 추가할 수 있다', (tester) async {
    await pumpDutyFree(tester);
    await tester.tap(_key('duty-free-scan'));
    await tester.pumpAndSettle();
    expect(find.text(ReceiptReviewScreen.currencyNeededMessage), findsNothing);
    expect(_key('receipt-currency-guessed'), findsNothing);
    expect(
      tester.widget<FilledButton>(_key('receipt-add')).onPressed,
      isNotNull,
    );
  });

  testWidgets('다시 찍기는 촬영을 다시 열고, 취소하면 면세 화면으로 돌아온다', (tester) async {
    var shots = 0;
    final storage = await pumpDutyFree(
      tester,
      picker: () async => ++shots == 1 ? 'photo.jpg' : null,
    );
    await tester.tap(_key('duty-free-scan'));
    await tester.pumpAndSettle();
    expect(find.text('영수증 확인'), findsOneWidget);

    await tester.tap(find.text('다시 찍기'));
    await tester.pumpAndSettle();
    expect(shots, 2);
    expect(find.text('영수증 확인'), findsNothing);
    expect(find.byType(DutyFreeScreen), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(storage.stored.items, isEmpty);

    // 다시 찍으면 검토 화면이 다시 열린다.
    shots = 0;
    await tester.tap(_key('duty-free-scan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('다시 찍기'));
    await tester.pumpAndSettle();
    expect(shots, 2);
  });

  testWidgets('영수증 금액을 0·잘못된 값으로 고치면 칸 오류를 보이고 추가를 막는다', (tester) async {
    final storage = await pumpDutyFree(tester);
    await tester.tap(_key('duty-free-scan'));
    await tester.pumpAndSettle();
    FilledButton add() => tester.widget<FilledButton>(_key('receipt-add'));

    for (final bad in ['1,5', 'abc', '', '0']) {
      await tester.enterText(_key('receipt-amount-0'), bad);
      await tester.pump();
      expect(find.text('금액 확인'), findsOneWidget, reason: bad);
      expect(add().onPressed, isNull, reason: bad);
    }

    // 고르지 않은 줄의 금액은 막지 않는다.
    await tester.tap(_key('receipt-line-0'));
    await tester.pump();
    expect(find.text('금액 확인'), findsNothing);
    expect(add().onPressed, isNotNull);

    await tester.tap(_key('receipt-line-0'));
    await tester.enterText(_key('receipt-amount-0'), '1,280');
    await tester.pump();
    expect(find.text('금액 확인'), findsNothing);
    await tester.tap(_key('receipt-add'));
    await tester.pumpAndSettle();
    expect(storage.stored.items.first.amount, 1280);
  });

  testWidgets('환율이 없는 주류는 주류 줄에 금액에서 뺐다고 알린다', (tester) async {
    await pumpDutyFree(
      tester,
      items: [
        dutyFreeItem(
          'a',
          category: DutyFreeCategory.liquor,
          currency: 'VND',
          volume: 0.7,
        ),
      ],
    );
    expect(find.textContaining('환율이 없는 주류 1개는 금액에서 뺐어요'), findsOneWidget);
  });

  testWidgets('용량을 모르는 주류·향수는 이내가 아니라 판정 불가이고 물건 줄에 확인 필요', (tester) async {
    await pumpDutyFree(
      tester,
      items: [
        dutyFreeItem('w', category: DutyFreeCategory.liquor, name: 'Whisky'),
        dutyFreeItem('p', category: DutyFreeCategory.perfume, name: 'Parfum'),
      ],
    );
    expect(find.text('이내'), findsNothing);
    expect(find.text('판정 불가'), findsNWidgets(2));
    expect(find.textContaining('병당 용량을 모르는 주류 1개'), findsOneWidget);
    expect(find.textContaining('개당 용량을 모르는 향수 1개'), findsOneWidget);
    expect(find.text('확인 필요'), findsNWidgets(2));
    expect(
      find.byKey(const ValueKey('duty-free-unknown-notice')),
      findsOneWidget,
    );
  });

  testWidgets('저장값 없이 환율을 처음 받는 중에도 별도 기준을 먼저 보이고, 받으면 남은 한도', (tester) async {
    final gate = Completer<void>();
    await pumpDutyFree(
      tester,
      rates: FakeDutyFreeRatesService(gate: gate),
      settle: false,
      items: [
        dutyFreeItem('g', amount: 100),
        dutyFreeItem(
          'p',
          category: DutyFreeCategory.perfume,
          quantity: 3,
          volume: 50,
        ),
      ],
    );
    // 기록·규칙을 읽는다(환율은 진행 표시가 끝없이 움직여 pumpAndSettle을 쓰지 않는다).
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(_key('duty-free-rates-loading'), findsOneWidget);
    expect(find.text('환율을 불러오는 중'), findsOneWidget);
    expect(find.text('판정할 수 없어요'), findsNothing);
    expect(find.text(DutyFreeScreen.ratesFailedMessage), findsNothing);
    expect(find.text('초과'), findsOneWidget, reason: '향수 150mL는 환율 없이 판정');

    gate.complete();
    await tester.pumpAndSettle();
    expect(_key('duty-free-rates-loading'), findsNothing);
    expect(find.text('남은 한도 \$700'), findsOneWidget);
  });

  testWidgets('저장된 환율을 먼저 보이고 새 값을 받으면 저장값 안내를 지운다', (tester) async {
    final gate = Completer<void>();
    await pumpDutyFree(
      tester,
      rates: FakeDutyFreeRatesService(
        cached: sampleRates(fetchedAt: DateTime(2026, 11, 27, 9), stale: true),
        gate: gate,
      ),
      items: [dutyFreeItem('g', amount: 100)],
    );
    expect(find.textContaining('저장된 환율로 계산했어요'), findsOneWidget);
    expect(find.text('남은 한도 \$700'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('저장된 환율로 계산했어요'), findsNothing);
    expect(find.text('남은 한도 \$700'), findsOneWidget);
  });
}
