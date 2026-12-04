import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/models/duty_free/duty_free_rules.dart';
import 'package:tripbler/widgets/duty_free/duty_free_list_parts.dart';

import '../../helpers/duty_free_rules_fixture.dart';

DutyFreeItem _tobacco(String type) => DutyFreeItem(
  id: 't1',
  category: DutyFreeCategory.tobacco,
  name: '담배',
  quantity: 1,
  volume: 20,
  amount: 40,
  currency: 'USD',
  place: PurchasePlace.local,
  purchasedAt: DateTime(2026, 12, 1),
  tobaccoType: type,
);

/// [sampleRules]에서 담배 종류 하나의 단위만 바꾼다.
DutyFreeRules _rulesWithUnit(String type, String unit) {
  final map = sampleRulesMap();
  final types = (map['tobacco'] as Map<String, dynamic>)['types'] as List;
  for (final t in types.cast<Map<String, dynamic>>()) {
    if (t['type'] == type) t['unit'] = unit;
  }
  return DutyFreeRules.fromJson(
    map,
    receivedAt: DateTime(2026, 12, 4),
    stale: false,
  );
}

Future<void> _pumpRow(
  WidgetTester tester,
  DutyFreeItem item,
  DutyFreeRules? rules,
) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: DutyFreeItemRow(
        item: item,
        rules: rules,
        rates: sampleRates(),
        onTap: () {},
      ),
    ),
  ),
);

void main() {
  testWidgets('규칙에 있는 담배 종류는 확인 필요를 붙이지 않는다', (tester) async {
    await _pumpRow(tester, _tobacco('CIGARETTE'), sampleRules());
    expect(find.text('확인 필요'), findsNothing);
  });

  testWidgets('규칙에 없는 담배 종류는 확인 필요를 붙인다', (tester) async {
    await _pumpRow(tester, _tobacco('SNUS'), sampleRules());
    expect(find.text('확인 필요'), findsOneWidget);
  });

  testWidgets('단위를 모르는 담배 종류는 확인 필요를 붙인다', (tester) async {
    await _pumpRow(
      tester,
      _tobacco('CIGARETTE'),
      _rulesWithUnit('CIGARETTE', 'POUCH'),
    );
    expect(find.text('확인 필요'), findsOneWidget);
  });

  testWidgets('규칙을 받기 전에는 종류만으로 확인 필요를 붙이지 않는다', (tester) async {
    await _pumpRow(tester, _tobacco('SNUS'), null);
    expect(find.text('확인 필요'), findsNothing);
  });
}
