import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/models/duty_free/duty_free_rules.dart';

import '../helpers/duty_free_screen_harness.dart';

/// 일반 한도에 출국 면세점 구매를 넣는지 모르는 규칙(앱이 계산하지 않는 규칙).
DutyFreeRules _rulesWithoutDomestic() {
  final map = sampleRulesMap();
  (map['basicAllowance']
          as Map<String, dynamic>)['includesDomesticDutyFreePurchases'] =
      false;
  return DutyFreeRules.fromJson(
    map,
    receivedAt: DateTime(2026, 11, 28, 14, 20),
    stale: false,
  );
}

void main() {
  testWidgets('환율을 받는 중에도 출국 면세점 사유를 함께 보이고, 받은 뒤에도 남긴다', (tester) async {
    final gate = Completer<void>();
    await pumpDutyFree(
      tester,
      rules: FakeDutyFreeRulesService(rules: _rulesWithoutDomestic()),
      rates: FakeDutyFreeRatesService(gate: gate),
      settle: false,
      items: [
        dutyFreeItem('g', amount: 100),
        dutyFreeItem(
          'd',
          amount: 50,
        ).copyWith(place: PurchasePlace.departureDutyFree),
      ],
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(find.text('환율을 불러오는 중'), findsOneWidget);
    expect(find.textContaining('환율을 받으면 금액 한도를 판정해요'), findsOneWidget);
    expect(
      find.textContaining('한도에 넣는지 모르는 출국 면세점 물건 1개도 판정에서 빠져요'),
      findsOneWidget,
    );

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('판정할 수 없어요'), findsOneWidget);
    expect(find.textContaining('한도에 넣는지 모르는 출국 면세점 물건 1개가 있어'), findsOneWidget);
  });

  testWidgets('환율을 받은 뒤 환율 없는 물건과 출국 면세점 사유를 함께 보인다', (tester) async {
    await pumpDutyFree(
      tester,
      rules: FakeDutyFreeRulesService(rules: _rulesWithoutDomestic()),
      items: [
        dutyFreeItem('g', amount: 100, currency: 'XYZ'),
        dutyFreeItem(
          'd',
          amount: 50,
        ).copyWith(place: PurchasePlace.departureDutyFree),
      ],
    );
    expect(find.text('판정할 수 없어요'), findsOneWidget);
    expect(find.textContaining('환율이 없는 물건 1개'), findsOneWidget);
    expect(find.textContaining('출국 면세점 물건 1개'), findsOneWidget);
  });

  testWidgets('저장된 규칙 안내는 앱을 다시 켜면 새로 받는다고 알린다', (tester) async {
    await pumpDutyFree(
      tester,
      rules: FakeDutyFreeRulesService(rules: sampleRules(stale: true)),
      items: [dutyFreeItem('g', amount: 100)],
    );
    expect(find.textContaining('저장된 면세 기준으로 계산했어요'), findsOneWidget);
    expect(find.textContaining('앱을 다시 켜면 새로 받아요.'), findsOneWidget);
    expect(find.textContaining('인터넷에 연결되면'), findsNothing);
  });

  testWidgets('저장된 환율 안내는 앱을 다시 켜면 새로 받는다고 알린다', (tester) async {
    await pumpDutyFree(
      tester,
      rates: FakeDutyFreeRatesService(
        cached: sampleRates(fetchedAt: DateTime(2026, 11, 27, 9), stale: true),
        fail: true,
      ),
      items: [dutyFreeItem('g', amount: 100)],
    );
    expect(find.textContaining('저장된 환율로 계산했어요'), findsOneWidget);
    expect(find.textContaining('앱을 다시 켜면 새로 받아요.'), findsOneWidget);
    expect(find.textContaining('인터넷에 연결되면'), findsNothing);
  });

  testWidgets('환율을 받는 중이어도 용량으로 확정된 주류 초과는 판정 불가가 아니라 초과로 보인다', (tester) async {
    final gate = Completer<void>();
    await pumpDutyFree(
      tester,
      rates: FakeDutyFreeRatesService(gate: gate),
      settle: false,
      items: [
        dutyFreeItem('g', amount: 100),
        dutyFreeItem(
          'l',
          category: DutyFreeCategory.liquor,
          quantity: 3,
          volume: 1,
        ),
      ],
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(find.text('환율을 불러오는 중'), findsOneWidget);
    expect(find.textContaining('주류 기준 초과'), findsOneWidget);
    expect(find.text('입국할 때 세관 신고가 필요할 수 있어요'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('주류 기준 초과'), findsOneWidget);
  });
}
