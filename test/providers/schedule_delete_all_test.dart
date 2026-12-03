import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/domain/schedule/schedule_delete_plan.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/models/duty_free/duty_free_travel.dart';
import 'package:tripbler/providers/duty_free/duty_free_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/services/schedule/schedule_backup_store.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';

import '../helpers/memory_schedule_storage.dart';
import '../helpers/memory_duty_free_storage.dart';

class _FailingBackups extends ScheduleBackupStore {
  @override
  Future<ScheduleBackup> addManual(String raw) async =>
      throw StateError('save');
}

void main() {
  final item = scheduleItem('a', startsAt: DateTime(2026, 12, 1));
  late MemoryScheduleStorage storage;
  late ScheduleBackupStore backups;

  Future<ProviderContainer> ready() async {
    final c = ProviderContainer.test(
      overrides: [
        scheduleStorageServiceProvider.overrideWithValue(storage),
        scheduleBackupStoreProvider.overrideWithValue(backups),
      ],
    );
    c.read(scheduleProvider);
    await pumpEventQueue();
    return c;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    storage = MemoryScheduleStorage([item]);
    backups = ScheduleBackupStore();
  });

  test('현재값이 다른 같은 id는 백업되지 않음, 전체 삭제는 보관함과 자동 백업 유지', () async {
    storage.archived.add(
      ArchivedScheduleItem(
        item: scheduleItem('old', startsAt: DateTime(2026, 11, 1)),
        archivedAt: DateTime(2026, 11, 2),
      ),
    );
    final earlier = scheduleItem('a', startsAt: item.startsAt, memo: '예전 메모');
    await backups.addAuto('broken');
    for (var i = 0; i < 3; i++) {
      await backups.addManual(
        SchedulePayload.encode(ScheduleData(items: [earlier])),
      );
    }
    final before = await backups.list();
    final oldest = before
        .where((b) => b.kind == ScheduleBackupKind.manual)
        .last
        .id;
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);
    final plan = await n.prepareDeleteAll();
    expect(plan.unbacked.map((i) => i.id), ['a']);
    expect(plan.replacedBackupAt, isNotNull);
    await n.deleteAll(plan, backup: true);
    expect(storage.stored, isEmpty);
    expect(storage.archived.single.item.id, 'old');
    final after = await backups.list();
    expect(after.where((b) => b.kind == ScheduleBackupKind.manual).length, 3);
    expect(after.any((b) => b.id == oldest), isFalse);
    expect(
      after.where((b) => b.kind == ScheduleBackupKind.auto).single.raw,
      'broken',
    );
    final restored = SchedulePayload.decode(after.first.raw).data;
    expect(restored.items.single.toJson(), item.toJson());
    expect(restored.archived.single.item.id, 'old');
  });

  test('완전한 백업이 있으면 누락 0개이고 백업 없이 삭제해도 기존 백업 유지', () async {
    await backups.addManual(
      SchedulePayload.encode(ScheduleData(items: [item])),
    );
    final before = await backups.list();
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);
    final plan = await n.prepareDeleteAll();
    expect(plan.unbacked, isEmpty);
    await n.deleteAll(plan, backup: false);
    expect(storage.stored, isEmpty);
    expect((await backups.list()).single.id, before.single.id);
  });

  test('백업 실패하면 일정을 저장하지 않고 기존 목록 유지', () async {
    backups = _FailingBackups();
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);
    final plan = await n.prepareDeleteAll();
    await expectLater(n.deleteAll(plan, backup: true), throwsStateError);
    expect(storage.saveCount, 0);
    expect(c.read(scheduleProvider).items.single.id, 'a');
  });

  test('보관함에만 백업한 일정을 꺼내면 삭제 전 새 백업이 필요하고 복원 가능하게 남긴다', () async {
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);
    await n.archive(item.id);
    await backups.addManual(
      SchedulePayload.encode(c.read(scheduleProvider).data),
    );
    await n.unarchive(item.id);

    final plan = await n.prepareDeleteAll();
    // 확인창은 이 목록이 비어 있지 않으면 삭제 전 백업을 기본 선택한다.
    expect(plan.unbacked.map((i) => i.id), [item.id]);
    await n.deleteAll(plan, backup: true);

    expect(storage.stored, isEmpty);
    final newest = SchedulePayload.decode(
      (await backups.list()).first.raw,
    ).data;
    expect(newest.items.single.toJson(), item.toJson());
    expect(newest.archived, isEmpty);
  });

  test('일정 저장 실패하면 목록 유지, 성공한 새 백업은 남김', () async {
    storage.failSave = true;
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);
    final plan = await n.prepareDeleteAll();
    await expectLater(
      n.deleteAll(plan, backup: true),
      throwsA(isA<Exception>()),
    );
    expect(c.read(scheduleProvider).items.single.id, 'a');
    expect((await backups.list()).length, 1);
  });

  test('확인 후 일정 또는 백업이 바뀌면 삭제하지 않고 다시 확인', () async {
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);
    final plan = await n.prepareDeleteAll();
    await n.add(scheduleItem('b', startsAt: DateTime(2026, 12, 2)));
    await expectLater(
      n.deleteAll(plan, backup: false),
      throwsA(isA<ScheduleDeleteChanged>()),
    );
    final newPlan = await n.prepareDeleteAll();
    await backups.addAuto('new damaged');
    await expectLater(
      n.deleteAll(newPlan, backup: true),
      throwsA(isA<ScheduleDeleteChanged>()),
    );
    expect(storage.stored.length, 2);
  });

  test('확인창 사이 백업 확인 기록만 바뀌면 그대로 삭제', () async {
    await backups.addAuto('damaged');
    final autoId = (await backups.list()).single.id;
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);
    final plan = await n.prepareDeleteAll();
    await backups.markSeen({autoId});
    await n.deleteAll(plan, backup: false);
    expect(c.read(scheduleProvider).items, isEmpty);
    expect((await backups.list()).single.seen, isTrue);
  });

  test('앞선 지연 저장이 끝난 뒤 최신 목록으로 검증해 삭제를 막음', () async {
    final c = await ready();
    final n = c.read(scheduleProvider.notifier);
    final plan = await n.prepareDeleteAll();
    storage.holdSave = Completer<void>();
    final add = n.add(scheduleItem('b', startsAt: DateTime(2026, 12, 2)));
    final deleting = expectLater(
      n.deleteAll(plan, backup: false),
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
        scheduleBackupStoreProvider.overrideWithValue(backups),
        dutyFreeStorageServiceProvider.overrideWithValue(duty),
      ],
    );
    c.read(dutyFreeProvider);
    await pumpEventQueue();
    final n = c.read(scheduleProvider.notifier);
    await n.deleteAll(await n.prepareDeleteAll(), backup: true);
    await pumpEventQueue();
    expect(duty.stored.travel!.returnDate, DateTime(2026, 12, 1));
    expect(duty.stored.travel!.returnFromSchedule, isFalse);
  });

  test('불러오기 실패와 빈 일정은 확인창 준비 불가', () async {
    storage.failLoad = true;
    final c = await ready();
    await expectLater(
      c.read(scheduleProvider.notifier).prepareDeleteAll(),
      throwsA(isA<ScheduleDeleteChanged>()),
    );
    storage.failLoad = false;
    storage.stored.clear();
    await c.read(scheduleProvider.notifier).retry();
    await expectLater(
      c.read(scheduleProvider.notifier).prepareDeleteAll(),
      throwsA(isA<ScheduleDeleteChanged>()),
    );
  });
}
