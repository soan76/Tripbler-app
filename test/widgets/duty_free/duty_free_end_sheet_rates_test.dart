import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/providers/duty_free/duty_free_provider.dart';

import '../../helpers/duty_free_screen_harness.dart';

Finder _key(String k) => find.byKey(ValueKey(k));

bool _confirmEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(_key('duty-free-end-confirm')).onPressed !=
    null;

/// 진행 표시가 끝없이 움직일 수 있어 pumpAndSettle 대신 시간만큼 그린다.
Future<void> _pumpFor(WidgetTester tester, [int ms = 600]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _openEnd(WidgetTester tester) async {
  await tester.ensureVisible(_key('duty-free-end-trip'));
  await tester.tap(_key('duty-free-end-trip'));
  await _pumpFor(tester);
}

void main() {
  testWidgets('환율을 처음 받는 중이면 기다리게 하고, 환율이 오면 합계를 남길 수 있다', (tester) async {
    final gate = Completer<void>();
    final storage = await pumpDutyFree(
      tester,
      rates: FakeDutyFreeRatesService(gate: gate),
      settle: false,
      items: [dutyFreeItem('a', amount: 120)],
    );
    await _pumpFor(tester, 300);
    await _openEnd(tester);

    expect(_key('duty-free-end-general-missing'), findsOneWidget);
    expect(find.textContaining('환율을 받는 중이에요'), findsOneWidget);
    expect(find.text('일반 물품 합계 없이 남기기'), findsOneWidget);
    expect(_confirmEnabled(tester), isFalse);

    gate.complete();
    await _pumpFor(tester);
    expect(_key('duty-free-end-general-missing'), findsNothing);
    expect(find.text('산 물건 1개 · 일반 물품 \$120'), findsOneWidget);
    expect(_confirmEnabled(tester), isTrue);

    await tester.tap(_key('duty-free-end-confirm'));
    await _pumpFor(tester);
    expect(storage.stored.travel, isNull);
    expect(storage.stored.pastTrips.single.generalUsd, 120);
  });

  testWidgets('환율을 받지 못하면 다시 시도를 두고, 다시 받으면 합계를 남긴다', (tester) async {
    final rates = FakeDutyFreeRatesService(fail: true);
    final storage = await pumpDutyFree(
      tester,
      rates: rates,
      items: [dutyFreeItem('a', amount: 120)],
    );
    await _openEnd(tester);

    expect(find.textContaining('환율을 받지 못해'), findsOneWidget);
    expect(_key('duty-free-end-rates-retry'), findsOneWidget);
    expect(_confirmEnabled(tester), isFalse);

    rates.fail = false;
    await tester.tap(_key('duty-free-end-rates-retry'));
    await _pumpFor(tester);
    expect(_key('duty-free-end-general-missing'), findsNothing);
    expect(_confirmEnabled(tester), isTrue);

    await tester.tap(_key('duty-free-end-confirm'));
    await _pumpFor(tester);
    expect(storage.stored.pastTrips.single.generalUsd, 120);
  });

  testWidgets('합계 없이 남기기를 직접 고른 경우만 합계 없이 저장한다', (tester) async {
    final storage = await pumpDutyFree(
      tester,
      rates: FakeDutyFreeRatesService(fail: true),
      items: [dutyFreeItem('a', amount: 120)],
    );
    await _openEnd(tester);
    expect(find.textContaining('일반 물품 합계는 계산하지 않고 저장돼요'), findsOneWidget);
    expect(_confirmEnabled(tester), isFalse);

    await tester.tap(_key('duty-free-end-without-general'));
    await _pumpFor(tester, 200);
    expect(_confirmEnabled(tester), isTrue);

    await tester.tap(_key('duty-free-end-confirm'));
    await _pumpFor(tester);
    expect(storage.stored.travel, isNull);
    final past = storage.stored.pastTrips.single;
    expect(past.generalUsd, isNull);
  });

  testWidgets('환율 없는 통화로 산 물건이 있어도 같은 안내와 직접 고르기를 따른다', (tester) async {
    final storage = await pumpDutyFree(
      tester,
      items: [dutyFreeItem('a', amount: 120, currency: 'XYZ')],
    );
    await _openEnd(tester);
    expect(find.textContaining('환율이 없는 통화로 산 물건이 있어'), findsOneWidget);
    expect(_key('duty-free-end-rates-retry'), findsNothing);
    expect(_confirmEnabled(tester), isFalse);

    await tester.tap(_key('duty-free-end-without-general'));
    await _pumpFor(tester, 200);
    await tester.tap(_key('duty-free-end-confirm'));
    await _pumpFor(tester);
    expect(storage.stored.pastTrips.single.generalUsd, isNull);
  });

  testWidgets('완전히 지우기는 환율이 없어도 그대로 마칠 수 있다', (tester) async {
    final storage = await pumpDutyFree(
      tester,
      rates: FakeDutyFreeRatesService(fail: true),
      items: [dutyFreeItem('a', amount: 120)],
    );
    await _openEnd(tester);
    await tester.tap(_key('duty-free-end-wipe'));
    await _pumpFor(tester, 200);
    expect(_key('duty-free-end-general-missing'), findsNothing);
    expect(_confirmEnabled(tester), isTrue);

    await tester.tap(_key('duty-free-end-confirm'));
    await _pumpFor(tester);
    expect(storage.stored.travel, isNull);
    expect(storage.stored.pastTrips, isEmpty);
  });

  testWidgets('합계 없이 남기기를 고른 뒤 환율이 오면 합계도 남긴다고 알리고 합계를 남긴다', (tester) async {
    final gate = Completer<void>();
    final storage = await pumpDutyFree(
      tester,
      rates: FakeDutyFreeRatesService(gate: gate),
      settle: false,
      items: [dutyFreeItem('a', amount: 120)],
    );
    await _pumpFor(tester, 300);
    await _openEnd(tester);
    await tester.tap(_key('duty-free-end-without-general'));
    await _pumpFor(tester, 200);
    expect(_key('duty-free-end-general-arrived'), findsNothing);

    gate.complete();
    await _pumpFor(tester);
    expect(_key('duty-free-end-general-missing'), findsNothing);
    expect(_key('duty-free-end-general-arrived'), findsOneWidget);
    expect(_confirmEnabled(tester), isTrue);

    await tester.tap(_key('duty-free-end-confirm'));
    await _pumpFor(tester);
    expect(storage.stored.pastTrips.single.generalUsd, 120);
  });

  testWidgets('저장하는 동안 마치기·취소·합계 없이 남기기·기록 고르기를 막는다', (tester) async {
    final storage = await pumpDutyFree(
      tester,
      rates: FakeDutyFreeRatesService(fail: true),
      items: [dutyFreeItem('a', amount: 120)],
    );
    await _openEnd(tester);
    await tester.tap(_key('duty-free-end-without-general'));
    await _pumpFor(tester, 200);

    final saveGate = Completer<void>();
    storage.saveGate = saveGate;
    await tester.tap(_key('duty-free-end-confirm'));
    await _pumpFor(tester, 200);
    expect(_confirmEnabled(tester), isFalse);
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '취소'))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<CheckboxListTile>(_key('duty-free-end-without-general'))
          .onChanged,
      isNull,
    );
    await tester.tap(_key('duty-free-end-wipe'));
    await _pumpFor(tester, 200);
    expect(
      tester.widget<RadioListTile<bool>>(_key('duty-free-end-wipe')).checked,
      isFalse,
    );
    expect(storage.stored.travel, isNotNull);

    saveGate.complete();
    await _pumpFor(tester);
    expect(storage.stored.travel, isNull);
    expect(storage.stored.pastTrips.single.generalUsd, isNull);
    expect(find.text('여행 마치기'), findsNothing);
  });

  testWidgets('그린 뒤 합계를 낼 수 없게 되면 오류 없이 직접 고르게 한다', (tester) async {
    final storage = await pumpDutyFree(
      tester,
      items: [dutyFreeItem('a', amount: 120)],
    );
    await _openEnd(tester);
    expect(_confirmEnabled(tester), isTrue);

    // 다시 그리기 전에 환율 없는 물건이 생겨 합계를 낼 수 없게 된다.
    final container = ProviderScope.containerOf(
      tester.element(_key('duty-free-end-confirm')),
    );
    await container
        .read(dutyFreeProvider.notifier)
        .add(dutyFreeItem('b', amount: 10, currency: 'XYZ'));
    await tester.tap(_key('duty-free-end-confirm'));
    await _pumpFor(tester);

    expect(storage.stored.travel, isNotNull);
    expect(storage.stored.pastTrips, isEmpty);
    expect(find.text('여행을 마치지 못했어요. 다시 시도해 주세요.'), findsNothing);
    expect(_key('duty-free-end-general-missing'), findsOneWidget);
    expect(_confirmEnabled(tester), isFalse);
  });
}
