import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/schedule/schedule_alarm_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/services/schedule/schedule_notification_service.dart';
import 'package:tripbler/widgets/schedule/schedule_alarm_field.dart';

import '../helpers/fake_schedule_notifications.dart';
import '../helpers/memory_schedule_storage.dart';
import '../helpers/schedule_screen_harness.dart';

final _save = find.widgetWithText(FilledButton, '저장');
final _deniedNote = find.text(
  ScheduleAlarmField.timelineNote(ScheduleAlarmStatus.denied)!.text,
);

void main() {
  Future<void> addWithAlarm(WidgetTester tester, String title) async {
    await tester.tap(scheduleAddFirst);
    await tester.pumpAndSettle();
    await tester.enterText(scheduleTitleField, title);
    await tester.ensureVisible(find.text('알림 없음'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('알림 없음'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30분 전'));
    await tester.pumpAndSettle();
  }

  testWidgets('알림을 고를 때 권한을 묻고, 계속 거부하면 저장은 되고 미예약으로 보인다', (tester) async {
    final notifications = FakeScheduleNotifications(
      permission: ScheduleAlarmPermission.notificationsDenied,
    );
    final harness = await pumpScheduleScreen(
      tester,
      notifications: notifications,
    );
    await addWithAlarm(tester, '루브르');

    expect(notifications.requestCount, 1);
    expect(find.text(ScheduleAlarmField.permissionMessage), findsOneWidget);
    await tester.tap(find.text(ScheduleAlarmField.openSettingsLabel));
    await tester.pumpAndSettle();
    expect(notifications.openedSettings, [
      ScheduleAlarmPermission.notificationsDenied,
    ]);
    // 저장 전에는 예약하지 않는다.
    expect(notifications.scheduleCount, 0);

    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(harness.storage.stored.single.title, '루브르');
    expect(_deniedNote, findsOneWidget);
    expect(notifications.pending, isEmpty);
  });

  testWidgets('권한이 있으면 저장한 뒤 예약하고 안내가 없다', (tester) async {
    final notifications = FakeScheduleNotifications();
    await pumpScheduleScreen(tester, notifications: notifications);
    await addWithAlarm(tester, '루브르');
    expect(find.text(ScheduleAlarmField.permissionMessage), findsNothing);
    expect(notifications.scheduleCount, 0);

    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(notifications.pending.values.single.title, '15:00 루브르');
    expect(notifications.pending.values.single.body, '30분 뒤 시작해요');
    expect(_deniedNote, findsNothing);
  });

  testWidgets('예약이 실패하면 타임라인에 알리고, 수정 화면의 다시 시도로 예약한다', (tester) async {
    final notifications = FakeScheduleNotifications()..failSchedule = true;
    await pumpScheduleScreen(
      tester,
      notifications: notifications,
      items: [
        scheduleItem(
          'a',
          title: '공항 이동',
          startsAt: scheduleTestNow.add(const Duration(hours: 3)),
          alarm: ScheduleAlarm.before30,
        ),
      ],
    );
    expect(find.text(ScheduleAlarmField.failedMessage), findsOneWidget);

    await tester.tap(find.text('공항 이동'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(ScheduleAlarmField.retryLabel));
    notifications.failSchedule = false;
    await tester.tap(find.text(ScheduleAlarmField.retryLabel));
    await tester.pumpAndSettle();
    expect(find.text(ScheduleAlarmField.retryLabel), findsNothing);
    expect(notifications.pending, hasLength(1));
  });

  testWidgets('한도를 넘은 알림은 예약 대기로 보인다', (tester) async {
    final notifications = FakeScheduleNotifications()..limit = 1;
    await pumpScheduleScreen(
      tester,
      notifications: notifications,
      items: [
        for (final (id, hours) in [('a', 3), ('b', 4)])
          scheduleItem(
            id,
            title: '일정 $id',
            startsAt: scheduleTestNow.add(Duration(hours: hours)),
            alarm: ScheduleAlarm.before30,
          ),
      ],
    );
    final waiting = ScheduleAlarmField.timelineNote(
      ScheduleAlarmStatus.waiting,
    )!.text;
    expect(find.text(waiting), findsOneWidget);
    expect(notifications.pending, hasLength(1));
  });

  testWidgets('알림을 취소하지 못하면 화면 위에 알리고 다시 시도로 취소한다', (tester) async {
    final notifications = FakeScheduleNotifications();
    final harness = await pumpScheduleScreen(
      tester,
      notifications: notifications,
      items: [
        scheduleItem(
          'a',
          title: '공항 이동',
          startsAt: scheduleTestNow.add(const Duration(hours: 3)),
          alarm: ScheduleAlarm.before30,
        ),
      ],
    );
    expect(notifications.pending, hasLength(1));
    notifications.failCancel = true;
    await harness.container.read(scheduleProvider.notifier).remove('a');
    await tester.pumpAndSettle();
    expect(find.text(ScheduleAlarmField.cancelFailedMessage), findsOneWidget);

    notifications.failCancel = false;
    await tester.tap(find.text(ScheduleAlarmField.retryLabel));
    await tester.pumpAndSettle();
    expect(find.text(ScheduleAlarmField.cancelFailedMessage), findsNothing);
    expect(notifications.pending, isEmpty);
  });
}
