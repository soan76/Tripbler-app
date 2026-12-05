import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/screens/schedule_backup_detail_screen.dart';
import 'package:tripbler/screens/schedule_backup_screen.dart';
import 'package:tripbler/screens/schedule_screen.dart';
import 'package:tripbler/services/schedule/schedule_backup_store.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/widgets/schedule/schedule_editor_sheet.dart';
import 'package:tripbler/widgets/schedule/schedule_device_backup_view.dart';
import 'package:tripbler/widgets/schedule/schedule_trash_view.dart';

import '../helpers/memory_schedule_storage.dart';
import '../helpers/schedule_screen_harness.dart';

// 보관함 › 휴지통 탭과 아래 "예전 백업" 묶음(설계 5-3, 목업 schedule-backup.html),
// 길게 눌러 순서 바꾸기(schedule.md 2-2).

final _restore = find.byKey(const ValueKey('schedule-backup-restore'));
final _empty = find.byKey(const ValueKey('schedule-trash-empty'));
Finder _trashRestore(String id) =>
    find.byKey(ValueKey('schedule-trash-restore-$id'));
Finder _trashDelete(String id) =>
    find.byKey(ValueKey('schedule-trash-delete-$id'));

List<ScheduleItem> _items() => [
  scheduleItem('a', title: '나리타 공항 도착', startsAt: DateTime(2026, 11, 28, 16)),
  scheduleItem('b', title: '센소지 구경', startsAt: DateTime(2026, 11, 28, 18)),
];

/// 휴지통 두 개: 오래전 지운 것(1시간 남음)이 앞, 방금 지운 것(29일 23시간 남음)이 뒤.
List<TrashedScheduleItem> _trashed() => [
  TrashedScheduleItem(
    item: scheduleItem(
      'old',
      title: '오래전 지운 일정',
      startsAt: DateTime(2026, 11, 1, 9),
    ),
    trashedAt: scheduleTestNow
        .subtract(TrashedScheduleItem.retention)
        .add(const Duration(hours: 1)),
  ),
  TrashedScheduleItem(
    item: scheduleItem(
      'new',
      title: '방금 지운 일정',
      startsAt: DateTime(2026, 11, 29, 10),
    ),
    trashedAt: scheduleTestNow.subtract(const Duration(hours: 1)),
  ),
];

/// 읽지 못해 보관한 백업 하나(예전 형식 항목).
final _autoBackup = {
  ScheduleBackupStore.storageKey: jsonEncode([
    {'savedAt': '2026-11-28T08:00:00.000', 'raw': '{'},
  ]),
};

/// 예전 `지금 백업`으로 남은 직접 백업 하나([items]의 원문).
Map<String, Object> _manualBackup(List<ScheduleItem> items) => {
  ScheduleBackupStore.storageKey: jsonEncode([
    {
      'id': 'm1',
      'kind': 'manual',
      'savedAt': '2026-11-28T08:00:00.000',
      'raw': SchedulePayload.encode(ScheduleData(items: items)),
    },
  ]),
};

BuildContext _ctx(WidgetTester tester) =>
    tester.element(find.byType(ScheduleScreen));

bool _enabled(WidgetTester tester, Finder button) =>
    tester.widget<ButtonStyleButton>(button).onPressed != null;

Future<void> _openTrash(WidgetTester tester) async {
  ScheduleBackupScreen.open(_ctx(tester));
  await tester.pumpAndSettle();
}

Finder _dialogButton(String label) => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.widgetWithText(TextButton, label),
);

void main() {
  testWidgets('보관함은 휴지통 탭부터 열고, 최근 지운 것부터 남은 날을 올림해 보인다', (tester) async {
    await pumpScheduleScreen(tester, items: _items(), trashed: _trashed());
    await _openTrash(tester);

    expect(find.text(ScheduleBackupScreen.title), findsOneWidget);
    expect(find.text('휴지통'), findsOneWidget);
    expect(find.text('서버 저장'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('방금 지운 일정')).dy,
      lessThan(tester.getTopLeft(find.text('오래전 지운 일정')).dy),
    );
    expect(find.textContaining('30일 남음'), findsOneWidget, reason: '29일 23시간');
    expect(find.textContaining('1일 남음'), findsOneWidget, reason: '1시간');
    expect(find.text('지금 백업'), findsNothing);
    expect(find.text(ScheduleLegacyBackupGroup.title), findsNothing);
  });

  test('남은 날은 일 단위로 올림한다', () {
    final now = DateTime(2026, 12, 5, 12);
    TrashedScheduleItem at(Duration ago) => TrashedScheduleItem(
      item: scheduleItem('x', startsAt: now),
      trashedAt: now.subtract(ago),
    );
    expect(ScheduleTrashView.daysLeft(at(const Duration(hours: 1)), now), 30);
    expect(ScheduleTrashView.daysLeft(at(const Duration(days: 29)), now), 1);
    expect(
      ScheduleTrashView.daysLeft(
        at(const Duration(days: 29, hours: 23, minutes: 59)),
        now,
      ),
      1,
    );
  });

  testWidgets('되살리면 휴지통에서 빠지고 타임라인에 돌아온다', (tester) async {
    final h = await pumpScheduleScreen(
      tester,
      items: _items(),
      trashed: _trashed(),
    );
    await _openTrash(tester);

    await tester.tap(_trashRestore('new'));
    await tester.pumpAndSettle();

    expect(find.text('방금 지운 일정'), findsNothing);
    expect(h.storage.trashed.map((t) => t.item.id), ['old']);
    expect(h.storage.stored.map((i) => i.id), contains('new'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('방금 지운 일정'), findsOneWidget);
  });

  testWidgets('영구 삭제는 확인창 뒤 그 일정만 지운다', (tester) async {
    final h = await pumpScheduleScreen(
      tester,
      items: _items(),
      trashed: _trashed(),
    );
    await _openTrash(tester);

    await tester.tap(_trashDelete('old'));
    await tester.pumpAndSettle();
    expect(find.text('"오래전 지운 일정"을(를) 영구 삭제할까요?'), findsOneWidget);
    expect(find.text('휴지통에서 지우면 되돌릴 수 없어요.'), findsOneWidget);
    await tester.tap(_dialogButton('취소'));
    await tester.pumpAndSettle();
    expect(h.storage.trashed, hasLength(2));

    await tester.tap(_trashDelete('old'));
    await tester.pumpAndSettle();
    await tester.tap(_dialogButton('영구 삭제'));
    await tester.pumpAndSettle();
    expect(find.text('오래전 지운 일정'), findsNothing);
    expect(h.storage.trashed.map((t) => t.item.id), ['new']);
    expect(h.storage.stored.map((i) => i.id), ['a', 'b']);
  });

  testWidgets('비우기는 확인창 뒤 휴지통을 모두 지우고, 빈 휴지통에서는 꺼진다', (tester) async {
    final h = await pumpScheduleScreen(
      tester,
      items: _items(),
      trashed: _trashed(),
    );
    await _openTrash(tester);

    await tester.tap(_empty);
    await tester.pumpAndSettle();
    expect(find.text('휴지통의 일정 2개를 모두 지울까요?'), findsOneWidget);
    await tester.tap(_dialogButton('비우기'));
    await tester.pumpAndSettle();

    expect(h.storage.trashed, isEmpty);
    expect(find.text(ScheduleTrashView.emptyText), findsOneWidget);
    expect(_enabled(tester, _empty), isFalse);
  });

  testWidgets('일정을 불러오지 못했으면 비우기를 막고 이유를 알린다', (tester) async {
    final h = await pumpScheduleScreen(tester, trashed: _trashed());
    h.storage.failLoad = true;
    h.container.invalidate(scheduleProvider);
    await tester.pumpAndSettle();

    await _openTrash(tester);
    expect(find.text(ScheduleTrashView.loadFailedText), findsOneWidget);
    expect(_enabled(tester, _empty), isFalse);
  });

  testWidgets('읽지 못한 일정 알림: 확인하면 보관함 휴지통 탭의 예전 백업으로 가고, 돌아오면 다시 뜨지 않는다', (
    tester,
  ) async {
    await pumpScheduleScreen(tester, items: _items(), prefs: _autoBackup);
    expect(find.text(ScheduleScreen.unreadNotice), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('schedule-unread-open')));
    await tester.pumpAndSettle();
    expect(find.byType(ScheduleBackupScreen), findsOneWidget);
    expect(find.byType(ScheduleTrashView), findsOneWidget);
    expect(find.text(ScheduleLegacyBackupGroup.title), findsOneWidget);
    expect(find.text('읽지 못해 보관'), findsOneWidget);
    expect(find.text('내용이 손상돼 읽을 수 없어요'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(ScheduleScreen.unreadNotice), findsNothing);
  });

  testWidgets('읽지 못한 일정 알림을 닫아도 다시 뜨지 않고, 타임라인 스크롤 위치는 그대로다', (tester) async {
    await pumpScheduleScreen(
      tester,
      prefs: _autoBackup,
      items: [
        for (var h = 6; h < 22; h++)
          scheduleItem('i$h', startsAt: DateTime(2026, 11, 28, h)),
      ],
    );
    final scrollable = find.byType(Scrollable).first;
    await tester.drag(scrollable, const Offset(0, -400));
    await tester.pumpAndSettle();
    final before = tester.state<ScrollableState>(scrollable).position.pixels;
    expect(before, greaterThan(0));

    await tester.tap(find.byKey(const ValueKey('schedule-unread-close')));
    await tester.pumpAndSettle();
    expect(find.text(ScheduleScreen.unreadNotice), findsNothing);
    final after = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    expect(after, before, reason: '타임라인을 새로 만들지 않는다');
  });

  testWidgets('예전 백업 삭제 확인창이 대상과 영향을 알리고, 다 지우면 묶음을 숨긴다', (tester) async {
    await pumpScheduleScreen(
      tester,
      items: _items(),
      prefs: _manualBackup(_items()),
    );
    await _openTrash(tester);
    expect(find.text(ScheduleLegacyBackupGroup.title), findsOneWidget);
    expect(find.text('직접 백업'), findsOneWidget);
    expect(find.text('되살릴 수 있는 일정 2개'), findsOneWidget);
    expect(find.text('지금 백업'), findsNothing);

    await tester.tap(find.bySemanticsLabel(RegExp('백업 삭제\$')));
    await tester.pumpAndSettle();
    expect(find.textContaining('을(를) 삭제할까요?'), findsOneWidget);
    expect(find.text('지금 일정과 휴지통은 바뀌지 않아요.'), findsOneWidget);
    expect(find.textContaining('잃는 일정은 없어요'), findsOneWidget);
    expect(find.text('삭제한 백업은 되돌릴 수 없어요.'), findsOneWidget);
    await tester.tap(_dialogButton('삭제'));
    await tester.pumpAndSettle();
    expect(find.text(ScheduleLegacyBackupGroup.title), findsNothing);
    expect(find.text('직접 백업'), findsNothing);
  });

  testWidgets('예전 백업 되살리기: 이미 있는 일정은 고르지 않고, 고른 일정만 더한 뒤 일정 화면으로 돌아간다', (
    tester,
  ) async {
    final h = await pumpScheduleScreen(
      tester,
      items: [_items().last],
      prefs: _manualBackup(_items()),
    );
    await _openTrash(tester);

    await tester.tap(find.text('직접 백업'));
    await tester.pumpAndSettle();
    expect(find.byType(ScheduleBackupDetailScreen), findsOneWidget);
    expect(find.text('이미 있음'), findsOneWidget);
    expect(find.text('이미 있는 일정 1개는 처음에 고르지 않았어요.'), findsOneWidget);
    final boxes = tester.widgetList<CheckboxListTile>(
      find.byType(CheckboxListTile),
    );
    expect(boxes.map((b) => b.value), [true, false], reason: 'a 고름, b 안 고름');

    await tester.tap(_restore);
    await tester.pumpAndSettle();
    expect(find.byType(ScheduleBackupScreen), findsNothing);
    expect(find.text('나리타 공항 도착'), findsOneWidget);
    expect(h.storage.stored.map((i) => i.id), ['a', 'b']);
  });

  testWidgets('예전 백업 되살리기는 일정을 불러오지 못한 상태에서 막는다', (tester) async {
    final h = await pumpScheduleScreen(
      tester,
      prefs: {
        ScheduleBackupStore.storageKey: jsonEncode([
          {
            'id': 'm1',
            'kind': 'manual',
            'savedAt': '2026-11-28T08:00:00.000',
            'raw': jsonEncode({
              'version': 2,
              'items': [_items().first.toJson()],
              'archived': [],
            }),
          },
        ]),
      },
    );
    h.storage.failLoad = true;
    h.container.invalidate(scheduleProvider);
    await tester.pumpAndSettle();
    expect(find.text(ScheduleScreen.loadFailedMessage), findsOneWidget);

    ScheduleBackupDetailScreen.open(_ctx(tester), 'm1');
    await tester.pumpAndSettle();
    expect(find.text(ScheduleBackupDetailScreen.blockedLabel), findsOneWidget);
    expect(_enabled(tester, _restore), isFalse);
  });

  testWidgets('길게 눌러 끌면 순서만 바뀌고, 짧게 누르면 수정 화면이 열린다', (tester) async {
    final h = await pumpScheduleScreen(tester, items: _items());
    final first = tester.getCenter(find.text('나리타 공항 도착'));
    final gesture = await tester.startGesture(first);
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      find.byType(ScheduleEditorSheet),
      findsNothing,
      reason: '끈 뒤에는 안 열림',
    );
    expect(h.storage.stored.map((i) => i.id), ['b', 'a']);
    expect(h.storage.stored.last.startsAt, DateTime(2026, 11, 28, 16));
    final top = tester.getTopLeft(find.text('센소지 구경')).dy;
    expect(top, lessThan(tester.getTopLeft(find.text('나리타 공항 도착')).dy));

    await tester.tap(find.text('센소지 구경'));
    await tester.pumpAndSettle();
    expect(find.byType(ScheduleEditorSheet), findsOneWidget);
  });

  testWidgets('낭독기의 아래로 옮기기 동작으로도 순서를 바꾼다', (tester) async {
    final h = await pumpScheduleScreen(tester, items: _items());
    final semantics = tester.ensureSemantics();
    final row = tester.getSemantics(find.bySemanticsLabel(RegExp('나리타 공항 도착')));
    final action = row.getSemanticsData().customSemanticsActionIds!.single;
    row.owner!.performAction(row.id, SemanticsAction.customAction, action);
    await tester.pumpAndSettle();
    expect(h.storage.stored.map((i) => i.id), ['b', 'a']);
    semantics.dispose();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('폭 320·글자 배율 $scale에서 긴 제목과 버튼이 넘치지 않고 탭에 개수를 보인다', (
      tester,
    ) async {
      final long = '아주 긴 일정 제목' * 6;
      await pumpScheduleScreen(
        tester,
        items: _items(),
        trashed: [
          TrashedScheduleItem(
            item: scheduleItem(
              'long',
              title: long,
              startsAt: DateTime(2026, 11, 29, 10),
            ),
            trashedAt: scheduleTestNow,
          ),
        ],
        size: const Size(320, 640),
        textScale: scale,
      );
      await _openTrash(tester);

      expect(tester.takeException(), isNull);
      expect(find.text(long), findsOneWidget);
      expect(find.text('1'), findsOneWidget, reason: '휴지통 탭의 개수');
      final restore = tester.getSize(_trashRestore('long'));
      expect(restore.height, greaterThanOrEqualTo(48));
      expect(
        tester.getRect(_trashDelete('long')).right,
        lessThanOrEqualTo(320),
      );
    });
  }
}
