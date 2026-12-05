import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/domain/schedule/schedule_alarm_plan.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/schedule/schedule_alarm_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/services/schedule/schedule_notification_service.dart';

import '../helpers/fake_schedule_notifications.dart';
import '../helpers/memory_schedule_storage.dart';

void main() {
  final now = DateTime(2026, 12, 3, 9);
  late MemoryScheduleStorage storage;
  late FakeScheduleNotifications notifications;

  ScheduleItem item(
    String id, {
    int hours = 3,
    ScheduleAlarm alarm = ScheduleAlarm.before30,
    String? title,
  }) => scheduleItem(
    id,
    startsAt: now.add(Duration(hours: hours)),
    alarm: alarm,
    title: title,
  );

  int idOf(String scheduleId) =>
      ScheduleAlarmRequest.notificationIdFor(scheduleId);

  Future<ProviderContainer> ready(List<ScheduleItem> items) async {
    storage = MemoryScheduleStorage(items);
    final c = ProviderContainer.test(
      overrides: [
        scheduleStorageServiceProvider.overrideWithValue(storage),
        scheduleNotificationServiceProvider.overrideWithValue(notifications),
        scheduleClockProvider.overrideWithValue(() => now),
      ],
    );
    c.read(scheduleAlarmProvider);
    await pumpEventQueue();
    return c;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    notifications = FakeScheduleNotifications();
  });

  test('알림 내용: 시각·제목, 남은 시간·장소', () {
    final request = ScheduleAlarmPlan.requestFor(
      scheduleItem(
        'a',
        startsAt: DateTime(2026, 12, 3, 15),
        title: '루브르 박물관',
        alarm: ScheduleAlarm.before60,
        place: const ScheduledPlace(name: '루브르'),
      ),
    )!;
    expect(request.title, '15:00 루브르 박물관');
    expect(request.body, '1시간 뒤 시작해요 · 루브르');
    expect(request.at, DateTime(2026, 12, 3, 14));
    expect(
      ScheduleAlarmPlan.requestFor(
        item('b', alarm: ScheduleAlarm.atStart),
      )!.body,
      '지금 시작해요',
    );
    expect(
      ScheduleAlarmPlan.requestFor(item('c', alarm: ScheduleAlarm.none)),
      isNull,
    );
    expect(idOf('a'), idOf('a'));
    expect(idOf('a'), isNot(idOf('b')));
  });

  test('앱을 켜면 저장된 일정을 예약하고 남은 다른 예약은 지운다', () async {
    notifications.pending[12345] = ScheduleAlarmPlan.requestFor(item('old'))!;
    final c = await ready([
      item('a'),
      item('b', alarm: ScheduleAlarm.none),
      item('c', hours: 0),
    ]);
    final state = c.read(scheduleAlarmProvider);
    expect(state.permission, ScheduleAlarmPermission.granted);
    expect(state.statusOf('a'), ScheduleAlarmStatus.scheduled);
    expect(state.statusOf('b'), ScheduleAlarmStatus.off);
    expect(state.statusOf('c'), ScheduleAlarmStatus.passed);
    expect(notifications.pending.keys, [idOf('a')]);
  });

  test('저장이 성공한 직후에 예약·변경·취소하고, 값이 같으면 다시 예약하지 않는다', () async {
    final c = await ready([item('a')]);
    final n = c.read(scheduleProvider.notifier);
    final before = notifications.scheduleCount;

    await n.add(item('b', hours: 5));
    await pumpEventQueue();
    expect(notifications.pending.keys, containsAll([idOf('a'), idOf('b')]));
    expect(notifications.scheduleCount, before + 1);

    await n.update(item('b', hours: 5, title: '바뀐 제목'));
    await pumpEventQueue();
    expect(notifications.pending[idOf('b')]!.title, endsWith('바뀐 제목'));
    expect(notifications.scheduleCount, before + 2);

    await n.move('b', 0);
    await pumpEventQueue();
    expect(notifications.scheduleCount, before + 2);

    await n.update(item('b', hours: 5, alarm: ScheduleAlarm.none));
    await pumpEventQueue();
    expect(notifications.pending.containsKey(idOf('b')), isFalse);

    await n.trash('a');
    await pumpEventQueue();
    expect(notifications.pending, isEmpty);
    expect(c.read(scheduleAlarmProvider).statusOf('a'), isNull);

    await n.restoreFromTrash({'a'});
    await pumpEventQueue();
    expect(notifications.pending.keys, [idOf('a')]);

    await n.trash('a');
    await pumpEventQueue();
    expect(notifications.pending, isEmpty);
  });

  test('저장이 실패하면 예약을 건드리지 않는다', () async {
    final c = await ready([item('a')]);
    final scheduled = notifications.pending[idOf('a')];
    storage.failSave = true;
    await expectLater(
      c.read(scheduleProvider.notifier).update(item('a', hours: 6)),
      throwsA(anything),
    );
    await expectLater(
      c.read(scheduleProvider.notifier).trash('a'),
      throwsA(anything),
    );
    await pumpEventQueue();
    expect(notifications.pending[idOf('a')], same(scheduled));
  });

  test('권한이 없으면 미예약, 알림을 고를 때 허용하면 저장된 일정을 예약한다', () async {
    notifications.permission = ScheduleAlarmPermission.exactAlarmDenied;
    final c = await ready([item('a')]);
    var state = c.read(scheduleAlarmProvider);
    expect(state.needsPermission, isTrue);
    expect(state.statusOf('a'), ScheduleAlarmStatus.denied);
    expect(notifications.pending, isEmpty);

    await c.read(scheduleAlarmProvider.notifier).openSettings();
    expect(notifications.openedSettings, [
      ScheduleAlarmPermission.exactAlarmDenied,
    ]);

    notifications.permissionAfterRequest = ScheduleAlarmPermission.granted;
    await c.read(scheduleAlarmProvider.notifier).requestPermission();
    state = c.read(scheduleAlarmProvider);
    expect(state.needsPermission, isFalse);
    expect(state.statusOf('a'), ScheduleAlarmStatus.scheduled);
    expect(notifications.pending.keys, [idOf('a')]);
  });

  test('다시 앞에 오면 권한 변화와 빠진 예약을 맞춘다', () async {
    final c = await ready([item('a'), item('b')]);
    final n = c.read(scheduleAlarmProvider.notifier);

    notifications.pending.remove(idOf('b'));
    await n.refresh();
    expect(notifications.pending.keys, containsAll([idOf('a'), idOf('b')]));

    notifications.permission = ScheduleAlarmPermission.notificationsDenied;
    await n.refresh();
    expect(
      c.read(scheduleAlarmProvider).statusOf('a'),
      ScheduleAlarmStatus.denied,
    );
    expect(notifications.pending, isEmpty);

    notifications.permission = ScheduleAlarmPermission.granted;
    await n.refresh();
    expect(notifications.pending.length, 2);
  });

  test('다시 앞에 와도 결과가 같으면 상태를 바꾸지 않는다', () async {
    final c = await ready([item('a'), item('b', alarm: ScheduleAlarm.none)]);
    var notified = 0;
    c.listen(scheduleAlarmProvider, (_, _) => notified++);
    await c.read(scheduleAlarmProvider.notifier).refresh();
    await c.read(scheduleAlarmProvider.notifier).refresh();
    expect(notified, 0);

    notifications.permission = ScheduleAlarmPermission.notificationsDenied;
    await c.read(scheduleAlarmProvider.notifier).refresh();
    expect(notified, 1);
  });

  test('예약에 실패하면 failed로 두고 다시 시도로 예약한다', () async {
    notifications.failSchedule = true;
    final c = await ready([item('a')]);
    expect(
      c.read(scheduleAlarmProvider).statusOf('a'),
      ScheduleAlarmStatus.failed,
    );
    notifications.failSchedule = false;
    await c.read(scheduleAlarmProvider.notifier).retry();
    expect(
      c.read(scheduleAlarmProvider).statusOf('a'),
      ScheduleAlarmStatus.scheduled,
    );
  });

  test('연달아 저장하면 마지막 값으로 예약된다', () async {
    final c = await ready([item('a')]);
    final n = c.read(scheduleProvider.notifier);
    await Future.wait([
      n.update(item('a', title: '첫째')),
      n.update(item('a', title: '둘째')),
      n.update(item('a', title: '셋째')),
    ]);
    await pumpEventQueue();
    expect(notifications.pending[idOf('a')]!.title, endsWith('셋째'));
  });

  test('취소에 실패하면 알리고, 다시 시도로 취소한다', () async {
    final c = await ready([item('a'), item('b')]);
    final n = c.read(scheduleProvider.notifier);
    notifications.failCancel = true;

    await n.trash('a');
    await pumpEventQueue();
    await n.update(item('b', alarm: ScheduleAlarm.none));
    await pumpEventQueue();
    expect(c.read(scheduleAlarmProvider).cancelFailed, isTrue);
    expect(notifications.pending.keys, containsAll([idOf('a'), idOf('b')]));

    // 다시 실패하면 안내가 남는다.
    await c.read(scheduleAlarmProvider.notifier).retry();
    expect(c.read(scheduleAlarmProvider).cancelFailed, isTrue);

    notifications.failCancel = false;
    await c.read(scheduleAlarmProvider.notifier).retry();
    expect(c.read(scheduleAlarmProvider).cancelFailed, isFalse);
    expect(notifications.pending, isEmpty);
  });

  test('기기 한도를 넘으면 가까운 알림부터 예약하고 나머지는 대기, 자리가 나면 채운다', () async {
    notifications.limit = 2;
    final c = await ready([
      item('far', hours: 9),
      item('a'),
      item('b', hours: 5),
    ]);
    var state = c.read(scheduleAlarmProvider);
    expect(notifications.pending.keys, unorderedEquals([idOf('a'), idOf('b')]));
    expect(state.statusOf('far'), ScheduleAlarmStatus.waiting);

    final n = c.read(scheduleProvider.notifier);
    await n.trash('a');
    await pumpEventQueue();
    expect(
      notifications.pending.keys,
      unorderedEquals([idOf('b'), idOf('far')]),
    );

    // 더 가까운 알림이 생기면 가장 먼 알림이 대기로 물러난다.
    await n.add(item('near', hours: 1));
    await pumpEventQueue();
    state = c.read(scheduleAlarmProvider);
    expect(
      notifications.pending.keys,
      unorderedEquals([idOf('near'), idOf('b')]),
    );
    expect(state.statusOf('far'), ScheduleAlarmStatus.waiting);
  });

  test('권한이 이미 있어도 알림을 고르면 실패·빠진 예약을 다시 맞춘다', () async {
    notifications.failSchedule = true;
    final c = await ready([item('a'), item('b')]);
    expect(
      c.read(scheduleAlarmProvider).statusOf('a'),
      ScheduleAlarmStatus.failed,
    );
    notifications.failSchedule = false;
    await c.read(scheduleAlarmProvider.notifier).requestPermission();
    expect(notifications.pending.length, 2);

    notifications.pending.remove(idOf('b'));
    await c.read(scheduleAlarmProvider.notifier).requestPermission();
    expect(notifications.pending.keys, containsAll([idOf('a'), idOf('b')]));
    expect(
      c.read(scheduleAlarmProvider).statusOf('a'),
      ScheduleAlarmStatus.scheduled,
    );
  });

  test('남은 예약 목록을 읽지 못하면 알리고, 다시 시도로 정리한다', () async {
    notifications.pending[12345] = ScheduleAlarmPlan.requestFor(item('old'))!;
    notifications.failPending = true;
    final c = await ready([item('a')]);
    expect(c.read(scheduleAlarmProvider).cancelFailed, isTrue);
    expect(notifications.pending.containsKey(12345), isTrue);

    notifications.failPending = false;
    await c.read(scheduleAlarmProvider.notifier).retry();
    expect(c.read(scheduleAlarmProvider).cancelFailed, isFalse);
    expect(notifications.pending.keys, [idOf('a')]);
  });

  test('한도 안에서 바뀌면 먼 알림을 먼저 취소하고 가까운 알림을 예약한다', () async {
    notifications.limit = 1;
    final c = await ready([item('a', hours: 5)]);
    notifications.calls.clear();
    await c.read(scheduleProvider.notifier).add(item('near', hours: 1));
    await pumpEventQueue();
    expect(notifications.calls, [
      'cancel:${idOf('a')}',
      'schedule:${idOf('near')}',
    ]);
    expect(notifications.pending.keys, [idOf('near')]);
  });

  test('취소하지 못한 알림을 다시 예약하다 실패하면 안내를 남긴다', () async {
    final c = await ready([item('a')]);
    final n = c.read(scheduleProvider.notifier);
    notifications.failCancel = true;
    await n.update(item('a', alarm: ScheduleAlarm.none));
    await pumpEventQueue();
    expect(c.read(scheduleAlarmProvider).cancelFailed, isTrue);

    notifications
      ..failCancel = false
      ..failSchedule = true;
    await n.update(item('a'));
    await pumpEventQueue();
    expect(
      c.read(scheduleAlarmProvider).statusOf('a'),
      ScheduleAlarmStatus.failed,
    );
    expect(c.read(scheduleAlarmProvider).cancelFailed, isTrue);

    notifications.failSchedule = false;
    await c.read(scheduleAlarmProvider.notifier).retry();
    expect(c.read(scheduleAlarmProvider).cancelFailed, isFalse);
    expect(notifications.pending.keys, [idOf('a')]);
  });
}
