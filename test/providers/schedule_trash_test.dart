import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/domain/schedule/schedule_backup_rules.dart';
import 'package:tripbler/domain/schedule/schedule_delete_plan.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/schedule/schedule_alarm_provider.dart';
import 'package:tripbler/providers/schedule/schedule_draft_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/services/schedule/schedule_notification_service.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';

import '../helpers/fake_schedule_notifications.dart';
import '../helpers/memory_schedule_storage.dart';

/// 마지막으로 저장한 원문을 남기는 저장소(버전 3 확인용).
class _RecordingStorage extends MemoryScheduleStorage {
  _RecordingStorage(super.items, [super.trashed]);

  String? lastRaw;

  @override
  Future<void> save(ScheduleData data) async {
    await super.save(data);
    lastRaw = SchedulePayload.encode(data);
  }
}

void main() {
  final now = DateTime(2026, 12, 5, 9);
  late _RecordingStorage storage;

  ScheduleItem at(String id, int hour, {int day = 6}) =>
      scheduleItem(id, startsAt: DateTime(2026, 12, day, hour));

  Future<ProviderContainer> ready(
    List<ScheduleItem> items, [
    List<TrashedScheduleItem> trashed = const [],
    List<Override> overrides = const [],
  ]) async {
    storage = _RecordingStorage(items, trashed);
    final c = ProviderContainer.test(
      overrides: [
        scheduleStorageServiceProvider.overrideWithValue(storage),
        scheduleClockProvider.overrideWithValue(() => now),
        ...overrides,
      ],
    );
    c.read(scheduleProvider);
    await pumpEventQueue();
    return c;
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('삭제', () {
    test('하나 삭제는 휴지통으로 옮기고 버전 3으로 한 번 저장한다', () async {
      final c = await ready([at('a', 9), at('b', 10)]);
      final n = c.read(scheduleProvider.notifier);
      final plan = await n.prepareDelete({'a'});
      expect(plan.items.map((i) => i.id), ['a']);
      await n.deleteItems(plan);

      final state = c.read(scheduleProvider);
      expect(state.items.map((i) => i.id), ['b']);
      expect(state.trashed.single.item.id, 'a');
      expect(state.trashed.single.trashedAt, now);
      expect(storage.saveCount, 1);
      expect(jsonDecode(storage.lastRaw!)['version'], 3);
      expect(storage.trashed.single.item.id, 'a');
    });

    test('전체 삭제는 모든 일정을 같은 시각으로 휴지통에 넣는다', () async {
      final c = await ready([at('a', 9), at('b', 10), at('c', 11)]);
      final n = c.read(scheduleProvider.notifier);
      final ids = {for (final i in c.read(scheduleProvider).items) i.id};
      await n.deleteItems(await n.prepareDelete(ids));

      final state = c.read(scheduleProvider);
      expect(state.items, isEmpty);
      expect(state.trashed.map((t) => t.item.id), ['a', 'b', 'c']);
      expect(state.trashed.map((t) => t.trashedAt).toSet(), {now});
    });

    test('서버 저장이 실패하면 일정·휴지통·저장소를 그대로 둔다', () async {
      final c = await ready([at('a', 9)]);
      final n = c.read(scheduleProvider.notifier);
      final plan = await n.prepareDelete({'a'});
      await expectLater(
        n.deleteItems(plan, saveToServer: () async => throw StateError('x')),
        throwsStateError,
      );
      final state = c.read(scheduleProvider);
      expect(state.items.single.id, 'a');
      expect(state.trashed, isEmpty);
      expect(storage.saveCount, 0);
      expect(storage.stored.single.id, 'a');
    });

    test('서버 저장이 성공하면 타임라인에서만 빼고 휴지통에는 넣지 않는다', () async {
      final c = await ready([at('a', 9), at('b', 10)]);
      final n = c.read(scheduleProvider.notifier);
      var called = 0;
      await n.deleteItems(
        await n.prepareDelete({'a'}),
        saveToServer: () async => called++,
      );
      final state = c.read(scheduleProvider);
      expect(called, 1);
      expect(state.items.map((i) => i.id), ['b']);
      expect(state.trashed, isEmpty);
      expect(storage.saveCount, 1);
    });

    test('확인 뒤 일정이 바뀌면 지우지 않고 서버에도 보내지 않는다', () async {
      final c = await ready([at('a', 9)]);
      final n = c.read(scheduleProvider.notifier);
      final plan = await n.prepareDelete({'a'});
      await n.add(at('b', 10));
      var called = 0;
      await expectLater(
        n.deleteItems(plan, saveToServer: () async => called++),
        throwsA(isA<ScheduleDeleteChanged>()),
      );
      expect(called, 0);
      expect(c.read(scheduleProvider).items, hasLength(2));
    });

    test('불러오기 전·대상 없음이면 확인창을 준비하지 않는다', () async {
      final c = await ready([at('a', 9)]);
      final n = c.read(scheduleProvider.notifier);
      await expectLater(
        n.prepareDelete({'none'}),
        throwsA(isA<ScheduleDeleteChanged>()),
      );
      await expectLater(
        n.prepareDelete({}),
        throwsA(isA<ScheduleDeleteChanged>()),
      );

      final failing = MemoryScheduleStorage([at('a', 9)])..failLoad = true;
      final f = ProviderContainer.test(
        overrides: [scheduleStorageServiceProvider.overrideWithValue(failing)],
      );
      f.read(scheduleProvider);
      await pumpEventQueue();
      await expectLater(
        f.read(scheduleProvider.notifier).prepareDelete({'a'}),
        throwsA(isA<ScheduleDeleteChanged>()),
      );
    });

    test('수정 중 일정 삭제는 휴지통으로 옮기고 작성을 끝낸다', () async {
      final c = await ready([at('a', 9)]);
      final draft = c.read(scheduleDraftProvider.notifier);
      draft.startEdit(storage.stored.single);
      final plan = await draft.prepareDelete();
      expect(plan!.items.single.id, 'a');
      expect(await draft.delete(), isTrue);
      expect(c.read(scheduleDraftProvider), isNull);
      expect(c.read(scheduleProvider).trashed.single.item.id, 'a');
    });

    test('수정 중 일정 삭제의 서버 저장이 실패하면 입력값을 그대로 둔다', () async {
      final c = await ready([at('a', 9)]);
      final draft = c.read(scheduleDraftProvider.notifier);
      draft.startEdit(storage.stored.single);
      await draft.prepareDelete();
      expect(
        await draft.delete(saveToServer: () async => throw StateError('x')),
        isFalse,
      );
      final failed = c.read(scheduleDraftProvider)!;
      expect(failed.deleteFailed, isTrue);
      expect(failed.deleteFailure, ScheduleDraftDeleteFailure.server);
      expect(failed.deleteError, isA<StateError>());
      expect(c.read(scheduleProvider).items.single.id, 'a');
    });

    test('수정 중 일정 삭제의 실패 이유를 기기 저장 실패·확인 뒤 바뀜으로 나눈다', () async {
      final c = await ready([at('a', 9), at('b', 10)]);
      final draft = c.read(scheduleDraftProvider.notifier);
      draft.startEdit(storage.stored.first);
      await draft.prepareDelete();
      await c.read(scheduleProvider.notifier).update(at('b', 11));
      expect(await draft.delete(), isFalse);
      expect(
        c.read(scheduleDraftProvider)!.deleteFailure,
        ScheduleDraftDeleteFailure.changed,
      );

      // 새로 확인하면 지난 실패 안내는 지운다.
      expect(await draft.prepareDelete(), isNotNull);
      expect(c.read(scheduleDraftProvider)!.deleteFailure, isNull);
      storage.failSave = true;
      expect(await draft.delete(), isFalse);
      final failed = c.read(scheduleDraftProvider)!;
      expect(failed.deleteFailure, ScheduleDraftDeleteFailure.storage);
      expect(failed.deleteError, isNull);
      expect(c.read(scheduleProvider).items, hasLength(2));
    });
  });

  group('되살리기·영구 삭제', () {
    TrashedScheduleItem trashed(ScheduleItem item, {int daysAgo = 1}) =>
        TrashedScheduleItem(
          item: item,
          trashedAt: now.subtract(Duration(days: daysAgo)),
        );

    test('되살리면 시각 자리로 들어가고 휴지통에서 빠진다', () async {
      final c = await ready([at('a', 9), at('c', 11)], [trashed(at('b', 10))]);
      await c.read(scheduleProvider.notifier).restoreFromTrash({'b'});
      final state = c.read(scheduleProvider);
      expect(state.items.map((i) => i.id), ['a', 'b', 'c']);
      expect(state.trashed, isEmpty);
    });

    test('타임라인에 같은 id가 있으면 새 id로 되살린다', () async {
      final c = await ready([at('a', 9)], [trashed(at('a', 10))]);
      await c.read(scheduleProvider.notifier).restoreFromTrash({'a'});
      final items = c.read(scheduleProvider).items;
      expect(items, hasLength(2));
      expect(items.map((i) => i.id).toSet(), hasLength(2));
      expect(items.last.startsAt, DateTime(2026, 12, 6, 10));
    });

    test('영구 삭제와 비우기', () async {
      final c = await ready([], [
        trashed(at('a', 9)),
        trashed(at('b', 10)),
        trashed(at('c', 11)),
      ]);
      final n = c.read(scheduleProvider.notifier);
      await n.deleteFromTrash({'a'});
      expect(c.read(scheduleProvider).trashed.map((t) => t.item.id), [
        'b',
        'c',
      ]);
      await n.emptyTrash();
      expect(c.read(scheduleProvider).trashed, isEmpty);
      expect(storage.trashed, isEmpty);
    });

    test('만료된 항목만 정리하고, 만료가 없으면 저장하지 않는다', () async {
      final c = await ready([at('x', 9)]);
      final n = c.read(scheduleProvider.notifier);
      await n.purgeExpiredTrash();
      expect(storage.saveCount, 0);

      // 불러온 뒤에 휴지통을 넣어 두고 직접 정리한다.
      final ids = {'x'};
      await n.deleteItems(await n.prepareDelete(ids));
      storage.saveCount = 0;
      await n.purgeExpiredTrash();
      expect(storage.saveCount, 0, reason: '방금 지운 것은 만료가 아니다');
    });

    test('불러온 직후 31일 지난 항목은 정리하고 미래 시각 항목은 남긴다', () async {
      final future = TrashedScheduleItem(
        item: at('future', 9),
        trashedAt: now.add(const Duration(days: 3)),
      );
      final c = await ready([], [
        trashed(at('old', 9), daysAgo: 31),
        trashed(at('new', 9)),
        future,
      ]);
      expect(c.read(scheduleProvider).trashed.map((t) => t.item.id), [
        'new',
        'future',
      ]);
      expect(storage.trashed.map((t) => t.item.id), ['new', 'future']);
      expect(storage.saveCount, 1);
    });
  });

  group('되살리기 규칙', () {
    test('휴지통에 있는 일정은 inTrash, id가 휴지통과 겹치면 새 id', () {
      final a = at('a', 9);
      final current = ScheduleData(
        trashed: [TrashedScheduleItem(item: a, trashedAt: now)],
      );
      expect(
        ScheduleBackupRules.match(current, a),
        ScheduleRestoreMatch.inTrash,
      );
      final restored = ScheduleBackupRules.prepareRestore(current, [
        a,
      ], now: now);
      expect(restored.single.id, isNot('a'));
    });
  });

  group('알림', () {
    test('휴지통으로 옮기면 취소하고 되살리면 다시 예약한다', () async {
      final notifications = FakeScheduleNotifications();
      final item = scheduleItem(
        'a',
        startsAt: now.add(const Duration(hours: 3)),
        alarm: ScheduleAlarm.before30,
      );
      final c = await ready(
        [item],
        const [],
        [scheduleNotificationServiceProvider.overrideWithValue(notifications)],
      );
      c.read(scheduleAlarmProvider);
      await pumpEventQueue();
      final id = ScheduleAlarmRequest.notificationIdFor('a');
      expect(notifications.pending.keys, [id]);

      final n = c.read(scheduleProvider.notifier);
      await n.deleteItems(await n.prepareDelete({'a'}));
      await pumpEventQueue();
      expect(notifications.pending, isEmpty);

      await n.restoreFromTrash({'a'});
      await pumpEventQueue();
      expect(notifications.pending.keys, [id]);
    });
  });
}
