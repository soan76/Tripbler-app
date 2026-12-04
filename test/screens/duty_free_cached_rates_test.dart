import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/duty_free/duty_free_rates.dart';
import 'package:tripbler/utils/duty_free/duty_free_format.dart';

import '../helpers/duty_free_screen_harness.dart';

/// 저장된 환율을 확인한 시각(화면 시계 [dutyFreeTestNow]보다 하루 전).
final _cachedAt = DateTime(2026, 11, 27, 9);

/// 저장된 환율(JPY 0.0067). 엔화 150,000 = \$1,005 → 한도 초과 \$205.
DutyFreeRates _cached() => sampleRates(fetchedAt: _cachedAt, stale: true);

/// 새로 받은 환율(JPY 0.007). 엔화 150,000 = \$1,050 → 한도 초과 \$250.
DutyFreeRates _fresh() => DutyFreeRates(
  usdPerUnit: const {'USD': 1, 'JPY': 0.007, 'KRW': 1 / 1390},
  fetchedAt: dutyFreeTestNow,
);

final _items = [dutyFreeItem('j', amount: 150000, currency: 'JPY')];

void main() {
  testWidgets('저장된 환율로 갱신하는 동안 일반 물품 초과를 그대로 보이고, 새 값으로 다시 계산한다', (
    tester,
  ) async {
    final gate = Completer<void>();
    await pumpDutyFree(
      tester,
      rates: FakeDutyFreeRatesService(
        rates: _fresh(),
        cached: _cached(),
        gate: gate,
      ),
      items: _items,
    );

    // 갱신 중: 저장값으로 계산한 초과가 보이고, 불러오는 중이나 판정 불가로 바뀌지 않는다.
    expect(find.text('한도 초과 \$205'), findsOneWidget);
    expect(find.text('입국할 때 세관 신고가 필요할 수 있어요'), findsOneWidget);
    expect(find.text('환율을 불러오는 중'), findsNothing);
    expect(find.text('판정할 수 없어요'), findsNothing);
    expect(
      find.textContaining(
        '저장된 환율로 계산했어요 · ${DutyFreeFormat.dateTime(_cachedAt)} 기준',
      ),
      findsOneWidget,
    );

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('한도 초과 \$250'), findsOneWidget);
    expect(find.textContaining('저장된 환율로 계산했어요'), findsNothing);
  });

  testWidgets('갱신에 실패하면 저장값과 원래 확인 시각으로 초과를 유지하고 오래된 값임을 알린다', (tester) async {
    final rates = FakeDutyFreeRatesService(fail: true, cached: _cached());
    await pumpDutyFree(tester, rates: rates, items: _items);

    expect(rates.calls, 1, reason: '저장값을 보인 뒤 새로 받기를 시도했다');
    expect(find.text('한도 초과 \$205'), findsOneWidget);
    expect(find.text('입국할 때 세관 신고가 필요할 수 있어요'), findsOneWidget);
    expect(
      find.textContaining(
        '저장된 환율로 계산했어요 · ${DutyFreeFormat.dateTime(_cachedAt)} 기준',
      ),
      findsOneWidget,
    );
    // 저장값이 있으면 실패 안내·환산 불가로 바꾸지 않는다.
    expect(find.textContaining('환율을 불러오지 못했어요'), findsNothing);
    expect(find.text('환산 불가'), findsNothing);
    expect(find.text('판정할 수 없어요'), findsNothing);
  });
}
