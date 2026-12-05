import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_provider.dart';
import 'package:tripbler/screens/schedule_backup_screen.dart';
import 'package:tripbler/screens/schedule_screen.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_schedule_server_backup_api.dart';
import '../helpers/memory_schedule_storage.dart';
import '../helpers/schedule_screen_harness.dart';

// 서버 저장 탭의 여러 개 지우기(설계 5-3 "여러 개 지우기"·"여러 개 삭제 API", 목업 pickView).

final _close = find.byKey(const ValueKey('schedule-server-select-close'));
final _toggleAll = find.byKey(const ValueKey('schedule-server-select-all'));
final _deletePicked = find.byKey(
  const ValueKey('schedule-server-select-delete'),
);

List<ScheduleItem> _items() => [
  scheduleItem('a', title: '나리타 공항 도착', startsAt: DateTime(2026, 11, 28, 16)),
];

String _raw() => SchedulePayload.encode(ScheduleData(items: _items()));

/// 이름이 [labels]인 기록들(목록에는 마지막 것이 맨 위).
FakeScheduleServerBackupApi _server(List<String> labels) {
  final server = FakeScheduleServerBackupApi(consented: true);
  for (final label in labels) {
    server.seed(_raw(), label: label);
  }
  return server;
}

Future<void> _openServerTab(WidgetTester tester) async {
  ScheduleBackupScreen.open(tester.element(find.byType(ScheduleScreen)));
  await tester.pumpAndSettle();
  await tester.tap(find.text('서버 저장'));
  await tester.pumpAndSettle();
}

Future<void> _longPress(WidgetTester tester, String label) async {
  await tester.longPress(find.text(label));
  await tester.pumpAndSettle();
}

bool _checked(WidgetTester tester, String label) =>
    tester
        .widget<Checkbox>(
          find.descendant(
            of: find.ancestor(
              of: find.text(label),
              matching: find.byType(InkWell),
            ),
            matching: find.byType(Checkbox),
          ),
        )
        .value ==
    true;

bool _enabled(WidgetTester tester, Finder button) =>
    tester.widget<ButtonStyleButton>(button).onPressed != null;

void main() {
  testWidgets('길게 누르면 선택 모드가 되어 누른 기록이 골라지고, 다른 기록을 눌러 더 고른다', (tester) async {
    final server = _server(['가', '나', '다']);
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);
    expect(find.text('삭제'), findsNWidgets(3), reason: '선택 모드가 아니면 줄마다 삭제');

    await _longPress(tester, '나');
    expect(find.text('1개 선택'), findsOneWidget);
    expect(_checked(tester, '나'), isTrue);
    expect(_checked(tester, '가'), isFalse);
    expect(find.text('삭제'), findsNothing, reason: '선택 모드에서는 줄마다 삭제를 숨긴다');
    expect(
      server.calls,
      isNot(contains('fetchPayload')),
      reason: '길게 누르면 열지 않음',
    );

    await tester.tap(find.text('가'));
    await tester.pumpAndSettle();
    expect(find.text('2개 선택'), findsOneWidget);
    expect(find.text('삭제 (2)'), findsOneWidget);

    await tester.tap(find.text('가'));
    await tester.pumpAndSettle();
    expect(find.text('1개 선택'), findsOneWidget);
  });

  testWidgets('전체 선택은 모두 고르고 선택 해제로 바뀌며, 0개면 삭제가 꺼진다', (tester) async {
    await pumpScheduleScreen(
      tester,
      items: _items(),
      serverBackups: _server(['가', '나', '다']),
    );
    await _openServerTab(tester);
    await _longPress(tester, '가');

    expect(find.text('전체 선택'), findsOneWidget);
    await tester.tap(_toggleAll);
    await tester.pumpAndSettle();
    expect(find.text('3개 선택'), findsOneWidget);
    expect(find.text('선택 해제'), findsOneWidget);

    await tester.tap(_toggleAll);
    await tester.pumpAndSettle();
    expect(find.text('0개 선택'), findsOneWidget);
    expect(find.text('전체 선택'), findsOneWidget);
    expect(_enabled(tester, _deletePicked), isFalse);
  });

  testWidgets('고른 기록만 확인창 뒤 여러 개 삭제 한 번으로 지우고 선택 모드를 끝낸다', (tester) async {
    final server = _server(['가', '나', '다']);
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);
    await _longPress(tester, '가');
    await tester.tap(find.text('다'));
    await tester.pumpAndSettle();

    await tester.tap(_deletePicked);
    await tester.pumpAndSettle();
    expect(find.text('서버 기록 2개를 삭제할까요?'), findsOneWidget);
    expect(find.text('"다", "가"'), findsOneWidget);
    expect(find.text('지금 일정과 휴지통은 바뀌지 않아요.'), findsOneWidget);
    expect(find.text('지운 기록은 되돌릴 수 없어요.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '2개 삭제'));
    await tester.pumpAndSettle();

    expect(server.deleteManyRequests, hasLength(1));
    expect(server.deleteManyRequests.single.toSet(), {'srv-0', 'srv-2'});
    expect(server.calls, isNot(contains('delete')));
    expect(server.backups.map((b) => b.summary.label), ['나']);
    expect(find.text('나'), findsOneWidget);
    expect(find.textContaining('개 선택'), findsNothing);
    expect(find.text('삭제'), findsOneWidget, reason: '줄마다 삭제가 돌아온다');
  });

  testWidgets('25개를 모두 골라 지우면 모두 삭제를 묻고 여러 개 삭제를 한 번만 부른다', (tester) async {
    final server = _server([for (var i = 0; i < 25; i++) '기록 $i']);
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);
    await _longPress(tester, '기록 24');
    await tester.tap(_toggleAll);
    await tester.pumpAndSettle();

    await tester.tap(_deletePicked);
    await tester.pumpAndSettle();
    expect(find.text('서버 기록 25개를 모두 삭제할까요?'), findsOneWidget);
    expect(find.text('"기록 24", "기록 23", "기록 22" 외 22개'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '25개 삭제'));
    await tester.pumpAndSettle();

    expect(server.calls.where((c) => c == 'deleteMany'), hasLength(1));
    expect(server.calls, isNot(contains('delete')));
    expect(server.deleteManyRequests.single, hasLength(25));
    expect(server.backups, isEmpty);
  });

  testWidgets('삭제가 실패하면 기록을 그대로 두고 선택 모드를 유지한 채 이유를 알린다', (tester) async {
    final server = _server(['가', '나']);
    server.failNext['deleteMany'] = FakeScheduleServerBackupApi.status(
      429,
      retry: const Duration(seconds: 30),
    );
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);
    await _longPress(tester, '가');
    await tester.tap(_toggleAll);
    await tester.pumpAndSettle();

    await tester.tap(_deletePicked);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '2개 삭제'));
    await tester.pumpAndSettle();

    expect(server.backups, hasLength(2));
    expect(find.text('2개 선택'), findsOneWidget);
    expect(find.text('요청이 많아요. 30초 뒤 다시 시도해 주세요'), findsOneWidget);
  });

  testWidgets('선택 모드는 앱 바와 탭 자리를 대신하고, 닫으면 끝난다', (tester) async {
    await pumpScheduleScreen(
      tester,
      items: _items(),
      serverBackups: _server(['가', '나']),
    );
    await _openServerTab(tester);

    await _longPress(tester, '가');
    expect(find.text('1개 선택'), findsOneWidget);
    await tester.tap(_close);
    await tester.pumpAndSettle();
    expect(find.textContaining('개 선택'), findsNothing);

    // 선택 모드 동안 선택 막대가 앱 바와 탭 자리를 대신한다(목업 pickView).
    await _longPress(tester, '가');
    final tabs = find.byKey(const ValueKey('schedule-backup-location'));
    expect(tabs, findsNothing);
    expect(find.text(ScheduleBackupScreen.title), findsNothing);
    await tester.tap(_close);
    await tester.pumpAndSettle();
    expect(tabs, findsOneWidget);
    expect(find.text(ScheduleBackupScreen.title), findsOneWidget);

    await tester.tap(find.text('휴지통'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('서버 저장'));
    await tester.pumpAndSettle();
    expect(find.textContaining('개 선택'), findsNothing);
    expect(find.text('삭제'), findsNWidgets(2));
  });

  testWidgets('선택 모드에서 뒤로 가기는 화면을 닫지 않고 선택 모드만 끝낸다', (tester) async {
    await pumpScheduleScreen(
      tester,
      items: _items(),
      serverBackups: _server(['가', '나']),
    );
    await _openServerTab(tester);
    await _longPress(tester, '가');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(ScheduleBackupScreen), findsOneWidget);
    expect(find.textContaining('개 선택'), findsNothing);
  });

  testWidgets('다시 불러온 목록에 없는 기록은 고른 것에서 빼고, 모두 사라지면 선택 모드를 끝낸다', (
    tester,
  ) async {
    final server = _server(['가', '나', '다']);
    final h = await pumpScheduleScreen(
      tester,
      items: _items(),
      serverBackups: server,
    );
    await _openServerTab(tester);
    await _longPress(tester, '가');
    await tester.tap(find.text('나'));
    await tester.pumpAndSettle();
    expect(find.text('2개 선택'), findsOneWidget);

    // 다른 기기에서 '나'를 지웠다.
    server.backups.removeWhere((b) => b.summary.label == '나');
    await h.container.read(scheduleServerBackupProvider.notifier).load();
    await tester.pumpAndSettle();
    expect(find.text('1개 선택'), findsOneWidget);
    expect(find.text('삭제 (1)'), findsOneWidget);

    server.backups.removeWhere((b) => b.summary.label == '가');
    await h.container.read(scheduleServerBackupProvider.notifier).load();
    await tester.pumpAndSettle();
    expect(find.textContaining('개 선택'), findsNothing);
    expect(find.text('다'), findsOneWidget);
  });

  testWidgets('선택 중 계정이 바뀌면 선택 모드를 끝내고 다시 열리지 않는다', (tester) async {
    final server = _server(['가', '나']);
    final h = await pumpScheduleScreen(
      tester,
      items: _items(),
      serverBackups: server,
    );
    await _openServerTab(tester);
    await _longPress(tester, '가');
    expect(find.text('1개 선택'), findsOneWidget);

    (h.container.read(authProvider.notifier) as FakeAuthNotifier)
        .signOutAndInAtOnce();
    await tester.pumpAndSettle();

    expect(find.textContaining('개 선택'), findsNothing);
    expect(find.text('삭제'), findsNWidgets(2));
  });

  testWidgets('여러 개 삭제 중에는 고르기와 전체 선택을 바꿀 수 없다', (tester) async {
    final server = _server(['가', '나', '다']);
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);
    await _longPress(tester, '가');
    await tester.tap(find.text('나'));
    await tester.pumpAndSettle();

    final hold = server.holdDelete = Completer<void>();
    await tester.tap(_deletePicked);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '2개 삭제'));
    await tester.pump();
    await tester.pump();

    expect(_enabled(tester, _toggleAll), isFalse);
    await tester.tap(find.text('다'), warnIfMissed: false);
    await tester.pump();
    expect(find.text('2개 선택'), findsOneWidget);
    expect(_checked(tester, '다'), isFalse);

    hold.complete();
    server.holdDelete = null;
    await tester.pumpAndSettle();
    expect(server.deleteManyRequests.single.toSet(), {'srv-0', 'srv-1'});
    expect(server.backups.map((b) => b.summary.label), ['다']);
  });
}
