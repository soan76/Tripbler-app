import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_state.dart';
import 'package:tripbler/screens/schedule_backup_detail_screen.dart';
import 'package:tripbler/screens/schedule_backup_screen.dart';
import 'package:tripbler/screens/schedule_screen.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';
import 'package:tripbler/widgets/schedule/schedule_server_backup_view.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_schedule_server_backup_api.dart';
import '../helpers/memory_schedule_storage.dart';
import '../helpers/schedule_screen_harness.dart';

// 보관함 › 서버 저장 탭(설계 5-3). 목록은 메타데이터만 받고 줄을 누를 때 원문을 내려받는다.
// 여러 개 지우기(선택 모드)는 schedule_server_selection_test.dart.

List<ScheduleItem> _items() => [
  scheduleItem('a', title: '나리타 공항 도착', startsAt: DateTime(2026, 11, 28, 16)),
];

String _raw(List<ScheduleItem> items) =>
    SchedulePayload.encode(ScheduleData(items: items));

Future<void> _openServerTab(WidgetTester tester) async {
  ScheduleBackupScreen.open(tester.element(find.byType(ScheduleScreen)));
  await tester.pumpAndSettle();
  await tester.tap(find.text('서버 저장'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('로그인 전이면 로그인 안내만 보이고 서버에 묻지 않는다', (tester) async {
    final server = FakeScheduleServerBackupApi();
    final harness = await pumpScheduleScreen(
      tester,
      items: _items(),
      serverBackups: server,
    );
    (harness.container.read(authProvider.notifier) as FakeAuthNotifier)
        .signOut();
    await tester.pump();

    await _openServerTab(tester);

    expect(find.text(ScheduleServerBackupView.signedOutText), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '로그인'), findsOneWidget);
    expect(server.calls, isEmpty);
  });

  testWidgets('목록은 이름·일정 수만 보이고 원문을 받지 않으며, 지금 백업·끄기 버튼이 없다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(_raw(_items()))
      ..seed(_raw(_items()), label: '오사카 · 3/2~3/5');
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);

    expect(find.text('오사카 · 3/2~3/5'), findsOneWidget);
    expect(find.text('기록'), findsOneWidget);
    expect(find.textContaining('일정 1개'), findsNWidgets(2));
    expect(server.calls, isNot(contains('fetchPayload')));
    expect(find.text('지금 백업'), findsNothing);
    expect(find.text('지금 저장'), findsNothing);
    expect(
      find.byKey(const ValueKey('schedule-server-backup-now')),
      findsNothing,
    );
    expect(find.text('서버 백업 끄기'), findsNothing);
    expect(find.text('서버 저장 끄기'), findsNothing);
  });

  testWidgets('연결 실패면 이유와 다시 시도를 보이고, 다시 시도하면 목록이 뜬다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(_raw(_items()));
    server.failNext['fetchConsent'] = FakeScheduleServerBackupApi.network();
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);

    expect(
      find.text(
        ScheduleServerBackupView.loadFailureTitle(
          ScheduleServerBackupFailure.offline,
        ),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.textContaining('일정 1개'), findsOneWidget);
  });

  testWidgets('줄을 누르면 원문을 받아 고른 일정을 되살린다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(
        _raw([
          scheduleItem(
            'z',
            title: '서버의 일정',
            startsAt: DateTime(2026, 11, 29, 10),
          ),
        ]),
      );
    final harness = await pumpScheduleScreen(
      tester,
      items: _items(),
      serverBackups: server,
    );
    await _openServerTab(tester);

    await tester.tap(find.textContaining('일정 1개'));
    await tester.pumpAndSettle();
    expect(server.calls.where((c) => c == 'fetchPayload'), hasLength(1));
    expect(find.byType(ScheduleBackupDetailScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('schedule-backup-restore')));
    await tester.pumpAndSettle();

    final titles = harness.container
        .read(scheduleProvider)
        .items
        .map((i) => i.title);
    expect(titles, contains('서버의 일정'));
  });

  testWidgets('로그아웃 상태로 탭을 연 뒤 로그인하면 목록을 불러온다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(_raw(_items()));
    final harness = await pumpScheduleScreen(
      tester,
      items: _items(),
      serverBackups: server,
    );
    final auth =
        harness.container.read(authProvider.notifier) as FakeAuthNotifier;
    auth.signOut();
    await tester.pump();
    await _openServerTab(tester);
    expect(find.text(ScheduleServerBackupView.signedOutText), findsOneWidget);

    auth.signIn();
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('일정 1개'), findsOneWidget);
  });

  testWidgets('탭을 연 채 계정이 바뀌면 새 계정의 목록을 불러온다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(_raw(_items()));
    final harness = await pumpScheduleScreen(
      tester,
      items: _items(),
      serverBackups: server,
    );
    await _openServerTab(tester);
    final lists = server.calls.where((c) => c == 'list').length;

    (harness.container.read(authProvider.notifier) as FakeAuthNotifier)
        .signOutAndInAtOnce();
    await tester.pumpAndSettle();

    expect(server.calls.where((c) => c == 'list').length, lists + 1);
    expect(find.textContaining('일정 1개'), findsOneWidget);
  });

  testWidgets('서버 탭을 다시 열면 목록을 다시 받고, 받는 동안 이전 목록을 그대로 보인다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(_raw(_items()), label: '첫 기록');
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);
    expect(find.text('첫 기록'), findsOneWidget);

    // 다른 기기에서 기록을 하나 더 만들었다.
    server.seed(_raw(_items()), label: '새 기록');
    await tester.tap(find.text('휴지통'));
    await tester.pumpAndSettle();
    final hold = server.holdList = Completer<void>();
    await tester.tap(find.text('서버 저장'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('첫 기록'), findsOneWidget);
    expect(find.text('새 기록'), findsNothing);

    hold.complete();
    server.holdList = null;
    await tester.pumpAndSettle();
    expect(find.text('새 기록'), findsOneWidget);
    expect(find.text('첫 기록'), findsOneWidget);
  });

  testWidgets('원문을 못 받으면 이유를 알리고, 다시 누르면 다시 받는다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(_raw(_items()));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.network();
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);

    await tester.tap(find.textContaining('일정 1개'));
    await tester.pumpAndSettle();
    expect(find.textContaining('인터넷에 연결되지 않아 내용을 받지 못했어요'), findsWidgets);
    expect(find.byType(ScheduleBackupDetailScreen), findsNothing);

    await tester.tap(find.textContaining('인터넷에 연결되지 않아 내용을 받지 못했어요').first);
    await tester.pumpAndSettle();
    expect(find.byType(ScheduleBackupDetailScreen), findsOneWidget);
  });

  testWidgets('서버가 읽을 수 없는 기록은 영구 오류로 보이고 다시 받지 않는다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(_raw(_items()));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.status(
      500,
      errorCode: 'SCHEDULE_BACKUP_UNREADABLE',
    );
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);

    await tester.tap(find.textContaining('일정 1개'));
    await tester.pumpAndSettle();
    final row = find.textContaining('서버에서 내용을 읽을 수 없는 백업이에요');
    expect(row, findsWidgets);

    await tester.tap(row.first);
    await tester.pumpAndSettle();
    expect(server.calls.where((c) => c == 'fetchPayload'), hasLength(1));
  });

  testWidgets('50개가 차면 목록 위에 가득 찼다고 알린다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true);
    for (var i = 0; i < 50; i++) {
      server.seed(_raw(_items()));
    }
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);

    expect(find.text(ScheduleServerBackupView.fullText), findsOneWidget);
  });

  testWidgets('기록을 지우면 되돌릴 수 없다고 확인한 뒤 하나 삭제를 부른다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(_raw(_items()));
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);

    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(find.text('"기록"을(를) 삭제할까요?'), findsOneWidget);
    expect(find.text('이 기록을 지우면 되돌릴 수 없어요.'), findsOneWidget);
    expect(find.textContaining('잃는'), findsNothing);
    await tester.tap(find.text('삭제').last);
    await tester.pumpAndSettle();

    expect(server.calls, contains('delete'));
    expect(server.calls, isNot(contains('deleteMany')));
    expect(server.calls, isNot(contains('fetchPayload')));
    expect(server.backups, isEmpty);
    expect(find.text(ScheduleServerBackupView.emptyText), findsOneWidget);
  });
}
