import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/schedule/schedule_backup_rules.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/schedule/schedule_draft_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';

import '../helpers/memory_schedule_storage.dart';

void main() {
  test('예전 알림값 기본은 소리, 진동은 JSON·귀국 표시·중복 복원에서 유지', () {
    final old = scheduleItem('a', startsAt: DateTime(2026, 12, 1));
    expect(
      ScheduleItem.tryParse(old.toJson())!.alarmMode,
      ScheduleAlarmMode.sound,
    );
    expect(old.matchesJson({...old.toJson(), 'alarmMode': 'sound'}), isTrue);
    final vibration = ScheduleItem.tryParse({
      ...old.toJson(),
      'alarmMode': 'vibration',
    })!;
    final read = SchedulePayload.decode(
      SchedulePayload.encode(ScheduleData(items: [vibration])),
    );
    expect(read.changed, isFalse);
    expect(read.data.items.single.alarmMode, ScheduleAlarmMode.vibration);
    expect(vibration.withReturn(true).alarmMode, ScheduleAlarmMode.vibration);
    final restored = ScheduleBackupRules.prepareRestore(
      ScheduleData(items: [vibration]),
      [vibration],
      now: DateTime(2026),
    );
    expect(restored.single.id, isNot(vibration.id));
    expect(restored.single.alarmMode, ScheduleAlarmMode.vibration);
    final unknownJson = {...old.toJson(), 'alarmMode': 'unknown'};
    final unknown = ScheduleItem.tryParse(unknownJson);
    expect(unknown?.alarmMode, ScheduleAlarmMode.sound);
    expect(unknown!.matchesJson(unknownJson), isFalse);
  });

  test('알림 방식만 수정해도 변경으로 판단하고 저장·휴지통·되살리기 유지', () async {
    final storage = MemoryScheduleStorage([
      scheduleItem(
        'a',
        startsAt: DateTime(2026, 12, 1),
        alarm: ScheduleAlarm.before5,
      ),
    ]);
    final c = ProviderContainer.test(
      overrides: [scheduleStorageServiceProvider.overrideWithValue(storage)],
    );
    c.read(scheduleProvider);
    await pumpEventQueue();
    final draft = c.read(scheduleDraftProvider.notifier);
    draft.startEdit(storage.stored.single);
    draft.setAlarmMode(ScheduleAlarmMode.vibration);
    expect(c.read(scheduleDraftProvider)!.isDirty, isTrue);
    await draft.save();
    final schedules = c.read(scheduleProvider.notifier);
    await schedules.trash('a');
    expect(storage.trashed.single.item.alarmMode, ScheduleAlarmMode.vibration);
    await schedules.restoreFromTrash({'a'});
    draft.startEdit(storage.stored.single);
    expect(
      c.read(scheduleDraftProvider)!.alarmMode,
      ScheduleAlarmMode.vibration,
    );
    expect(c.read(scheduleDraftProvider)!.isDirty, isFalse);
  });
}
