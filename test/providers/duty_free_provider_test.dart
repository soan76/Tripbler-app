import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/duty_free/duty_free_calculator.dart';
import 'package:tripbler/models/duty_free/duty_free_codes.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/models/duty_free/duty_free_rates.dart';
import 'package:tripbler/models/duty_free/duty_free_travel.dart';
import 'package:tripbler/providers/duty_free/duty_free_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';

import '../helpers/duty_free_rules_fixture.dart';
import '../helpers/memory_duty_free_storage.dart';
import '../helpers/memory_schedule_storage.dart';

Future<ProviderContainer> _ready(
  MemoryDutyFreeStorage storage, {
  DateTime Function()? clock,
}) async {
  final container = ProviderContainer.test(
    overrides: [
      dutyFreeStorageServiceProvider.overrideWithValue(storage),
      scheduleStorageServiceProvider.overrideWithValue(MemoryScheduleStorage()),
      dutyFreeRulesServiceProvider.overrideWithValue(
        FakeDutyFreeRulesService(),
      ),
      dutyFreeRatesServiceProvider.overrideWithValue(
        FakeDutyFreeRatesService(),
      ),
      if (clock != null) dutyFreeClockProvider.overrideWithValue(clock),
    ],
  );
  container.read(dutyFreeProvider);
  await Future<void>.delayed(Duration.zero);
  return container;
}

final _travel = DutyFreeTravel(
  countries: const ['JP'],
  startedAt: DateTime(2026, 11, 22),
);

void main() {
  test('추가·수정·삭제·출생 연도·여행 마치기를 저장한다', () async {
    final storage = MemoryDutyFreeStorage(
      DutyFreeTrip(travel: _travel, legacyAdult: true),
    );
    final c = await _ready(storage);
    final n = c.read(dutyFreeProvider.notifier);
    expect(c.read(dutyFreeProvider).isReady, isTrue);
    expect(c.read(dutyFreeProvider).birthYear, isNull);

    await n.add(dutyFreeItem('a'));
    await n.update(dutyFreeItem('a', amount: 200));
    expect(storage.stored.items.single.amount, 200);

    await n.addReceipt([dutyFreeItem('b'), dutyFreeItem('c')], 'key');
    expect(c.read(dutyFreeProvider).items.length, 3);
    expect(c.read(dutyFreeProvider).trip.receiptKeys, {'key'});

    await n.remove('a');
    expect(storage.stored.items.map((i) => i.id), ['b', 'c']);

    await n.saveTravel(
      countries: const ['JP'],
      returnDate: null,
      returnFromSchedule: false,
      birthYear: 1995,
    );
    expect(storage.stored.birthYear, 1995);
    expect(storage.stored.legacyAdult, isTrue, reason: '예전 답은 지우지 않는다');
    await n.endTravel(keepSummary: false);
    expect(storage.stored.travel, isNull);
    expect(storage.stored.pastTrips, isEmpty);
    expect(storage.stored.items, isEmpty);
    expect(storage.stored.receiptKeys, isEmpty);
    expect(storage.stored.birthYear, 1995, reason: '출생 연도는 그대로 둔다');
    expect(storage.stored.legacyAdult, isTrue);
  });

  test('여행이 없으면 물건 추가·영수증 추가·수정을 막고 저장하지 않는다', () async {
    final storage = MemoryDutyFreeStorage(
      DutyFreeTrip(items: [dutyFreeItem('a')]),
    );
    final c = await _ready(storage);
    final n = c.read(dutyFreeProvider.notifier);
    await expectLater(n.add(dutyFreeItem('b')), throwsStateError);
    await expectLater(
      n.addReceipt([dutyFreeItem('c')], 'key'),
      throwsStateError,
    );
    await expectLater(
      n.update(dutyFreeItem('a', amount: 200)),
      throwsStateError,
    );
    expect(storage.saveCount, 0);
    expect(c.read(dutyFreeProvider).items.single.amount, 100);
  });

  test('지난 여행의 끝난 날은 귀국일과 오늘 중 이른 날이고 시작일보다 이르지 않다', () async {
    Future<DateTime> endOn(DutyFreeTravel travel, DateTime now) async {
      final storage = MemoryDutyFreeStorage(DutyFreeTrip(travel: travel));
      final c = await _ready(storage, clock: () => now);
      final shown = c.read(dutyFreeProvider.notifier).endSummary()!.to;
      await c.read(dutyFreeProvider.notifier).endTravel(keepSummary: true);
      expect(storage.stored.pastTrips.single.to, shown);
      return shown;
    }

    DutyFreeTravel travel({DateTime? returnDate}) => DutyFreeTravel(
      countries: const ['JP'],
      startedAt: DateTime(2026, 11, 22),
      returnDate: returnDate,
    );
    final now = DateTime(2026, 11, 28, 14, 20);
    // 귀국일 전에 일찍 마치면 오늘.
    expect(
      await endOn(travel(returnDate: DateTime(2026, 11, 30)), now),
      DateTime(2026, 11, 28),
    );
    // 귀국일이 지난 뒤에 마치면 귀국일.
    expect(
      await endOn(travel(returnDate: DateTime(2026, 11, 26)), now),
      DateTime(2026, 11, 26),
    );
    // 귀국일이 없으면 오늘.
    expect(await endOn(travel(), now), DateTime(2026, 11, 28));
    // 귀국일이 시작일보다 이르면 시작일.
    expect(
      await endOn(travel(returnDate: DateTime(2026, 11, 20)), now),
      DateTime(2026, 11, 22),
    );
  });

  test('저장에 실패하면 예외를 던지고 상태는 그대로', () async {
    final storage = MemoryDutyFreeStorage(
      DutyFreeTrip(items: [dutyFreeItem('a')]),
    );
    final c = await _ready(storage);
    storage.failSave = true;
    await expectLater(
      c.read(dutyFreeProvider.notifier).remove('a'),
      throwsA(anything),
    );
    expect(c.read(dutyFreeProvider).items.single.id, 'a');
  });

  test('불러오기에 실패하면 바꾸지 못하고 다시 시도로 읽는다', () async {
    final storage = MemoryDutyFreeStorage()..failLoad = true;
    final c = await _ready(storage);
    expect(c.read(dutyFreeProvider).status, DutyFreeLoadStatus.failed);
    await expectLater(
      c.read(dutyFreeProvider.notifier).add(dutyFreeItem('a')),
      throwsStateError,
    );
    expect(storage.saveCount, 0);

    storage.failLoad = false;
    await c.read(dutyFreeProvider.notifier).retry();
    expect(c.read(dutyFreeProvider).isReady, isTrue);
  });

  test('요약은 규칙·환율·기록이 모두 있을 때 계산한다', () async {
    final storage = MemoryDutyFreeStorage(
      DutyFreeTrip(
        birthYear: 1990,
        travel: _travel,
        items: [
          dutyFreeItem('a', amount: 900, taxCategory: DutyFreeCodes.generalTax),
          dutyFreeItem(
            'b',
            category: DutyFreeCategory.tobacco,
            quantity: 3,
            volume: 20,
            tobaccoType: DutyFreeCodes.cigarette,
          ),
        ],
      ),
    );
    final c = await _ready(storage);
    await c.read(dutyFreeRulesProvider.future);
    await c.read(dutyFreeRatesProvider.future);
    final s = c.read(dutyFreeSummaryProvider)!;
    expect(s.age, AgeEligibility.eligible);
    expect(s.general.over, isTrue);
    expect(s.tobacco.amounts, {DutyFreeCodes.cigarette: 60});
    expect(s.tobacco.status, SeparateLimitStatus.within);
    expect(s.tax!.estimate, isNotNull);
  });

  test('출생 연도가 없으면 주류·담배는 판정 불가', () async {
    final storage = MemoryDutyFreeStorage(
      DutyFreeTrip(
        travel: _travel,
        legacyAdult: true,
        items: [
          dutyFreeItem('b', category: DutyFreeCategory.liquor, volume: 0.7),
        ],
      ),
    );
    final c = await _ready(storage);
    await c.read(dutyFreeRulesProvider.future);
    await c.read(dutyFreeRatesProvider.future);
    final s = c.read(dutyFreeSummaryProvider)!;
    expect(s.age, AgeEligibility.needsBirthYear);
    expect(s.liquor.status, SeparateLimitStatus.unknown);
  });

  test('지난 여행 요약에 주류 용량·담배 종류별 양·판정 불가 수·규칙 버전을 남긴다', () async {
    final storage = MemoryDutyFreeStorage(
      DutyFreeTrip(
        birthYear: 1990,
        travel: _travel,
        items: [
          dutyFreeItem('a', amount: 100, taxCategory: DutyFreeCodes.generalTax),
          dutyFreeItem(
            'l',
            category: DutyFreeCategory.liquor,
            quantity: 2,
            volume: 0.7,
          ),
          dutyFreeItem(
            't',
            category: DutyFreeCategory.tobacco,
            quantity: 2,
            volume: 20,
            tobaccoType: DutyFreeCodes.cigarette,
          ),
          dutyFreeItem('old', category: DutyFreeCategory.tobacco),
        ],
      ),
    );
    final c = await _ready(storage);
    await c.read(dutyFreeRulesProvider.future);
    await c.read(dutyFreeRatesProvider.future);
    await c.read(dutyFreeProvider.notifier).endTravel(keepSummary: true);
    final past = storage.stored.pastTrips.single;
    expect(past.generalUsd, 100);
    expect(past.liquorBottles, 2);
    expect(past.liquorLiters, closeTo(1.4, 1e-9));
    expect(past.tobacco, {DutyFreeCodes.cigarette: 40});
    expect(past.tobaccoUnknownItems, 1);
    expect(past.rulesVersion, 'KR-2026-12-04');
  });

  test('환율이 없는 물건이 있으면 지난 여행의 일반 물품 금액을 남기지 않는다', () async {
    final storage = MemoryDutyFreeStorage(
      DutyFreeTrip(
        birthYear: 1990,
        travel: _travel,
        items: [dutyFreeItem('a', currency: 'TWD')],
      ),
    );
    final container = ProviderContainer.test(
      overrides: [
        dutyFreeStorageServiceProvider.overrideWithValue(storage),
        scheduleStorageServiceProvider.overrideWithValue(
          MemoryScheduleStorage(),
        ),
        dutyFreeRulesServiceProvider.overrideWithValue(
          FakeDutyFreeRulesService(),
        ),
        dutyFreeRatesServiceProvider.overrideWithValue(
          FakeDutyFreeRatesService(
            rates: DutyFreeRates(
              usdPerUnit: const {'USD': 1, 'KRW': 1 / 1390},
              fetchedAt: DateTime(2026, 11, 28),
            ),
          ),
        ),
      ],
    );
    container.read(dutyFreeProvider);
    await Future<void>.delayed(Duration.zero);
    await container.read(dutyFreeRulesProvider.future);
    await container.read(dutyFreeRatesProvider.future);
    expect(container.read(dutyFreeSummaryProvider)!.general.unknown, isTrue);
    // 합계 없이 남기기를 고르지 않으면 마치지 않는다(저장하지 않음).
    await expectLater(
      container.read(dutyFreeProvider.notifier).endTravel(keepSummary: true),
      throwsStateError,
    );
    expect(storage.stored.pastTrips, isEmpty);
    await container
        .read(dutyFreeProvider.notifier)
        .endTravel(keepSummary: true, allowMissingGeneral: true);
    expect(storage.stored.pastTrips.single.generalUsd, isNull);
  });
}
