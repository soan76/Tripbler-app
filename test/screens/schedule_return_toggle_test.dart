import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';

import '../helpers/memory_schedule_storage.dart';
import '../helpers/schedule_screen_harness.dart';

// "이 날 귀국해요"(docs/mockups/schedule.md 2-3절): 두 번째 일정부터, 하나만, 타임라인 꼬리표.

final _toggle = find.byKey(const ValueKey('schedule-return'));
final _tag = find.byKey(const ValueKey('schedule-return-tag'));

Future<void> _openDate(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('schedule-date')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('첫 일정에는 귀국 표시가 없다', (tester) async {
    await pumpScheduleScreen(tester);
    await tester.tap(scheduleAddFirst);
    await tester.pumpAndSettle();
    await _openDate(tester);
    expect(_toggle, findsNothing);
  });

  testWidgets('두 번째 일정에서 켜고 저장하면 타임라인에 귀국 꼬리표가 붙는다', (tester) async {
    final h = await pumpScheduleScreen(
      tester,
      items: [
        scheduleItem(
          'a',
          startsAt: DateTime(2026, 11, 29, 9),
          title: '호텔 체크아웃',
        ),
      ],
    );
    expect(_tag, findsNothing);
    await tester.tap(scheduleAddNext);
    await tester.pumpAndSettle();
    await tester.enterText(scheduleTitleField, '공항 이동');
    await _openDate(tester);
    expect(_toggle, findsOneWidget);
    expect(find.textContaining('귀국 일정은 하나만'), findsOneWidget);

    await tester.ensureVisible(_toggle);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    expect(find.textContaining('· 귀국'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('schedule-calendar-return')),
      findsOneWidget,
    );

    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(h.storage.stored.where((i) => i.isReturn).single.title, '공항 이동');
    expect(_tag, findsOneWidget);
  });

  testWidgets('다른 귀국 일정이 있으면 그 일정을 알리고, 켜고 저장하면 이 일정으로 바뀐다', (tester) async {
    final h = await pumpScheduleScreen(
      tester,
      items: [
        scheduleItem(
          'a',
          startsAt: DateTime(2026, 11, 30, 9),
          title: '공항 이동',
        ).withReturn(true),
        scheduleItem('b', startsAt: DateTime(2026, 11, 30, 12), title: '면세점'),
      ],
    );
    expect(_tag, findsOneWidget);
    await tester.tap(find.text('면세점'));
    await tester.pumpAndSettle();
    await _openDate(tester);
    expect(find.textContaining('지금 귀국 일정: 공항 이동'), findsOneWidget);

    await tester.ensureVisible(_toggle);
    await tester.tap(_toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('수정'));
    await tester.pumpAndSettle();
    final items = h.container.read(scheduleProvider).items;
    expect(
      [
        for (final i in items)
          if (i.isReturn) i.id,
      ],
      ['b'],
    );
    expect(_tag, findsOneWidget);
  });
}
