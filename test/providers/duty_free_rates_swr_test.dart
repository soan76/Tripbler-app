import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/duty_free/duty_free_calculator.dart';
import 'package:tripbler/models/duty_free/duty_free_codes.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/models/duty_free/duty_free_travel.dart';
import 'package:tripbler/providers/duty_free/duty_free_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';

import '../helpers/duty_free_rules_fixture.dart';
import '../helpers/memory_duty_free_storage.dart';
import '../helpers/memory_schedule_storage.dart';

final _travel = DutyFreeTravel(
  countries: const ['JP'],
  startedAt: DateTime(2026, 11, 22),
);

final _cachedAt = DateTime(2026, 11, 27, 9);
final _freshAt = DateTime(2026, 11, 28, 14, 20);

ProviderContainer _container(
  FakeDutyFreeRatesService rates, {
  MemoryDutyFreeStorage? storage,
  FakeDutyFreeRulesService? rules,
}) => ProviderContainer.test(
  retry: (_, _) => null,
  overrides: [
    dutyFreeStorageServiceProvider.overrideWithValue(
      storage ?? MemoryDutyFreeStorage(),
    ),
    scheduleStorageServiceProvider.overrideWithValue(MemoryScheduleStorage()),
    dutyFreeRulesServiceProvider.overrideWithValue(
      rules ?? FakeDutyFreeRulesService(),
    ),
    dutyFreeRatesServiceProvider.overrideWithValue(rates),
  ],
);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('환율 저장값 먼저 보이기', () {
    test('저장값을 먼저 오래된 값으로 보이고, 새로 받으면 바꾼다', () async {
      final gate = Completer<void>();
      final service = FakeDutyFreeRatesService(
        rates: sampleRates(fetchedAt: _freshAt),
        cached: sampleRates(fetchedAt: _cachedAt, stale: true),
        gate: gate,
      );
      final c = _container(service);
      c.listen(dutyFreeRatesProvider, (_, _) {});
      final first = await c.read(dutyFreeRatesProvider.future);
      expect(first.stale, isTrue);
      expect(first.fetchedAt, _cachedAt);
      expect(service.calls, 1, reason: '저장값을 보인 뒤에도 새로 받는다');

      gate.complete();
      await _settle();
      await _settle();
      final now = c.read(dutyFreeRatesProvider).value!;
      expect(now.stale, isFalse);
      expect(now.fetchedAt, _freshAt);
    });

    test('새로 받지 못하면 저장값을 그대로 두고 오류로 바꾸지 않는다', () async {
      final service = FakeDutyFreeRatesService(
        fail: true,
        cached: sampleRates(fetchedAt: _cachedAt, stale: true),
      );
      final c = _container(service);
      c.listen(dutyFreeRatesProvider, (_, _) {});
      await c.read(dutyFreeRatesProvider.future);
      await _settle();
      await _settle();
      final async = c.read(dutyFreeRatesProvider);
      expect(async.hasError, isFalse);
      expect(async.value!.stale, isTrue);
      expect(async.value!.fetchedAt, _cachedAt);
    });

    test('저장값이 없고 받지 못하면 오류, 다시 시도(invalidate)로 다시 받는다', () async {
      final service = FakeDutyFreeRatesService(fail: true);
      final c = _container(service);
      c.listen(dutyFreeRatesProvider, (_, _) {});
      await expectLater(
        c.read(dutyFreeRatesProvider.future),
        throwsA(anything),
      );
      expect(c.read(dutyFreeRatesProvider).hasError, isTrue);

      service.fail = false;
      c.invalidate(dutyFreeRatesProvider);
      final rates = await c.read(dutyFreeRatesProvider.future);
      expect(rates.stale, isFalse);
      expect(service.calls, 2);
    });

    test('정리된 뒤 늦게 온 새 값은 반영하지 않고 오류도 내지 않는다', () async {
      final gate = Completer<void>();
      final service = FakeDutyFreeRatesService(
        cached: sampleRates(fetchedAt: _cachedAt, stale: true),
        gate: gate,
      );
      final c = _container(service);
      c.listen(dutyFreeRatesProvider, (_, _) {});
      await c.read(dutyFreeRatesProvider.future);
      c.dispose();
      gate.complete();
      await _settle();
      await _settle();
    });

    test('invalidate 전에 시작한 늦은 응답은 새로 만든 값을 덮지 않는다', () async {
      final gate = Completer<void>();
      final service = FakeDutyFreeRatesService(
        rates: sampleRates(fetchedAt: _freshAt),
        cached: sampleRates(fetchedAt: _cachedAt, stale: true),
        gate: gate,
      );
      final c = _container(service);
      c.listen(dutyFreeRatesProvider, (_, _) {});
      await c.read(dutyFreeRatesProvider.future);
      // 두 번째 build: 저장값이 바뀌었고 받기는 바로 실패한다.
      service
        ..gate = null
        ..fail = true
        ..cached = sampleRates(fetchedAt: DateTime(2026, 11, 28), stale: true);
      c.invalidate(dutyFreeRatesProvider);
      await c.read(dutyFreeRatesProvider.future);
      gate.complete();
      await _settle();
      await _settle();
      expect(
        c.read(dutyFreeRatesProvider).value!.fetchedAt,
        DateTime(2026, 11, 28),
      );
    });

    test('저장값 없이 처음 받는 중에도 요약은 환율 없이 수량·용량을 판정한다', () async {
      final gate = Completer<void>();
      final storage = MemoryDutyFreeStorage(
        DutyFreeTrip(
          birthYear: 1990,
          travel: _travel,
          items: [
            dutyFreeItem('g', amount: 100),
            dutyFreeItem(
              'p',
              category: DutyFreeCategory.perfume,
              quantity: 3,
              volume: 50,
            ),
          ],
        ),
      );
      final c = _container(
        FakeDutyFreeRatesService(gate: gate),
        storage: storage,
      );
      c.listen(dutyFreeSummaryProvider, (_, _) {});
      await c.read(dutyFreeRulesProvider.future);
      await _settle();
      expect(c.read(dutyFreeRatesProvider).isLoading, isTrue);
      final loading = c.read(dutyFreeSummaryProvider)!;
      expect(loading.perfume.status, SeparateLimitStatus.over);
      expect(loading.general.unknown, isTrue, reason: '금액은 이내로 보지 않는다');

      gate.complete();
      await c.read(dutyFreeRatesProvider.future);
      await _settle();
      final ready = c.read(dutyFreeSummaryProvider)!;
      expect(ready.general.unknown, isFalse);
      expect(ready.general.remainingUsd, 700);
    });
  });

  test('규칙 없이 여행을 마쳐도 담배 종류별 양·모르는 담배 수·요약 판을 남긴다', () async {
    final storage = MemoryDutyFreeStorage(
      DutyFreeTrip(
        birthYear: 1990,
        travel: _travel,
        items: [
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
    final c = _container(
      FakeDutyFreeRatesService(),
      storage: storage,
      rules: FakeDutyFreeRulesService(fail: true),
    );
    c.read(dutyFreeProvider);
    await _settle();
    await expectLater(c.read(dutyFreeRulesProvider.future), throwsA(anything));
    await c.read(dutyFreeRatesProvider.future);
    await c.read(dutyFreeProvider.notifier).endTravel(keepSummary: true);
    final past = storage.stored.pastTrips.single;
    expect(past.tobacco, {DutyFreeCodes.cigarette: 40});
    expect(past.tobaccoUnknownItems, 1);
    expect(past.rulesVersion, isNull);
    expect(past.summaryVersion, PastDutyFreeTrip.currentSummaryVersion);
    expect(past.legacy, isFalse);
    expect(past.generalUsd, 0);
  });
}
