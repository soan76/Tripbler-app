import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/screens/schedule_screen.dart';
import 'package:tripbler/widgets/schedule/schedule_delete_all_action.dart';
import 'package:tripbler/widgets/schedule/schedule_alarm_field.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';

import '../helpers/memory_schedule_storage.dart';

void main() {
  final item = scheduleItem('a', startsAt: DateTime(2026, 12, 1));
  Future<MemoryScheduleStorage> pump(
    WidgetTester tester, {
    bool empty = false,
    bool fail = false,
    bool small = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = small
        ? const Size(320, 640)
        : const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final storage = MemoryScheduleStorage(empty ? [] : [item])..failLoad = fail;
    final c = ProviderContainer.test(
      overrides: [scheduleStorageServiceProvider.overrideWithValue(storage)],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(small ? 2 : 1)),
            child: child!,
          ),
          home: const Scaffold(appBar: _Bar(), body: ScheduleScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    return storage;
  }

  testWidgets('누락 제목·기간·보존 대상 확인 후 기본 백업을 남기고 빈 화면으로', (tester) async {
    final storage = await pump(tester);
    await tester.tap(find.byKey(const ValueKey('schedule-delete-all')));
    await tester.pumpAndSettle();
    expect(find.text('현재 일정 1개'), findsOneWidget);
    expect(find.text('백업에 없는 일정 1개'), findsOneWidget);
    expect(find.text('• 일정 a'), findsOneWidget);
    expect(find.text('보관함과 백업은 그대로예요.'), findsOneWidget);
    expect(
      tester
          .widget<CheckboxListTile>(
            find.byKey(const ValueKey('schedule-delete-backup')),
          )
          .value,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('schedule-confirm-delete-all')));
    await tester.pumpAndSettle();
    expect(storage.stored, isEmpty);
    expect(find.text(ScheduleScreen.emptyMessage), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('schedule-delete-all')))
          .onPressed,
      isNull,
    );
    expect(
      (await SharedPreferences.getInstance()).getString(
        'schedule.items.v1.backups',
      ),
      isNotNull,
    );
  });

  testWidgets('작은 화면 큰 글자에서 확인창 스크롤·취소 가능, 원본 유지', (tester) async {
    final storage = await pump(tester, small: true);
    await tester.tap(find.byKey(const ValueKey('schedule-delete-all')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(storage.stored.single.id, 'a');
  });

  testWidgets('일정 없음·불러오기 실패는 삭제 버튼 비활성', (tester) async {
    await pump(tester, empty: true);
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('schedule-delete-all')))
          .onPressed,
      isNull,
    );
    await pump(tester, fail: true);
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('schedule-delete-all')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('알림 없음은 방식 숨김, 켜면 소리·진동 중 선택', (tester) async {
    var alarm = ScheduleAlarm.none;
    var mode = ScheduleAlarmMode.sound;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return ScheduleAlarmField(
                alarm: alarm,
                mode: mode,
                isPassed: false,
                onPressed: () {},
                onModeChanged: (value) => setState(() => mode = value),
              );
            },
          ),
        ),
      ),
    );
    expect(find.text('소리'), findsNothing);
    update(() => alarm = ScheduleAlarm.before5);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '소리')).selected,
      isTrue,
    );
    await tester.tap(find.text('진동'));
    await tester.pumpAndSettle();
    expect(mode, ScheduleAlarmMode.vibration);
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '진동')).selected,
      isTrue,
    );
    expect(find.text(ScheduleAlarmField.permissionMessage), findsNothing);
  });
}

class _Bar extends StatelessWidget implements PreferredSizeWidget {
  const _Bar();
  @override
  Size get preferredSize => const Size.fromHeight(56);
  @override
  Widget build(BuildContext context) => AppBar(
    title: const Text('일정'),
    actions: const [ScheduleDeleteAllAction()],
  );
}
