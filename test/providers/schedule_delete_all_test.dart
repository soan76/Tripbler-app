import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/domain/schedule/schedule_delete_plan.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/models/duty_free/duty_free_travel.dart';
import 'package:tripbler/providers/duty_free/duty_free_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';

import '../helpers/memory_schedule_storage.dart';
import '../helpers/memory_duty_free_storage.dart';

// 전체 삭제(설계 2026-12-05 5-2절): 모든 일정을 휴지통으로 옮긴다.

void main() {
  final item = scheduleItem('a', startsAt: DateTime(2026, 12, 1));
  late MemoryScheduleStorage storage;

  Future<ProviderContainer> ready() async {
    final c = ProviderContainer.test(
      overrides: [scheduleStorageServiceProvider.overrideWithValue(storage)],
    );
    c.read(scheduleProvider);
    await pumpEventQueue();
    return c;
  }

  Future<ScheduleDeletePlan> prepareAll(ProviderContainer c) => c
      .read(scheduleProvider.notifier)
      .prepareDelete({for (final i in c.read(scheduleProvider).items) i.id});

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    storage = MemoryScheduleStorage([item]);
  });

  test('일정 저장 실패하면 목록과 휴지통을 그대로 둔다', () async {
    storage.failSave = true;
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);
    await expectLater(
      n.deleteItems(await prepareAll(c)),
      throwsA(isA<Exception>()),
    );
    expect(c.read(scheduleProvider).items.single.id, 'a');
    expect(c.read(scheduleProvider).trashed, isEmpty);
  });

  test('확인 후 일정이 바뀌면 삭제하지 않고 다시 확인', () async {
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);
    final plan = await prepareAll(c);
    await n.add(scheduleItem('b', startsAt: DateTime(2026, 12, 2)));
    await expectLater(
      n.deleteItems(plan),
      throwsA(isA<ScheduleDeleteChanged>()),
    );
    expect(storage.stored.length, 2);
  });

  test('앞선 지연 저장이 끝난 뒤 최신 목록으로 검증해 삭제를 막음', () async {
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);
    final plan = await prepareAll(c);
    storage.holdSave = Completer<void>();
    final add = n.add(scheduleItem('b', startsAt: DateTime(2026, 12, 2)));
    final deleting = expectLater(
      n.deleteItems(plan),
      throwsA(isA<ScheduleDeleteChanged>()),
    );
    storage.holdSave!.complete();
    await add;
    await deleting;
    expect(storage.stored.length, 2);
  });

  test('귀국 일정 전체 삭제 후 면세는 마지막 날짜를 유지하고 직접 선택으로 전환', () async {
    storage.stored = [item.withReturn(true)];
    final duty = MemoryDutyFreeStorage(
      DutyFreeTrip(
        travel: DutyFreeTravel(
          countries: const ['JP'],
          startedAt: DateTime(2026, 11, 28),
          returnDate: item.startsAt,
          returnFromSchedule: true,
        ),
      ),
    );
    final c = ProviderContainer.test(
      overrides: [
        scheduleStorageServiceProvider.overrideWithValue(storage),
        dutyFreeStorageServiceProvider.overrideWithValue(duty),
      ],
    );
    c.read(dutyFreeProvider);
    await pumpEventQueue();
    await c.read(scheduleProvider.notifier).deleteItems(await prepareAll(c));
    await pumpEventQueue();
    expect(duty.stored.travel!.returnDate, DateTime(2026, 12, 1));
    expect(duty.stored.travel!.returnFromSchedule, isFalse);
  });

  test('불러오기 실패와 빈 일정은 확인창 준비 불가', () async {
    storage.failLoad = true;
    final c = await ready();
    await expectLater(prepareAll(c), throwsA(isA<ScheduleDeleteChanged>()));
    storage.failLoad = false;
    storage.stored.clear();
    await c.read(scheduleProvider.notifier).retry();
    await expectLater(prepareAll(c), throwsA(isA<ScheduleDeleteChanged>()));
  });
}
