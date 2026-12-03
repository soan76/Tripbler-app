import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_state.dart';
import 'package:tripbler/screens/schedule_backup_screen.dart';
import 'package:tripbler/screens/schedule_screen.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';
import 'package:tripbler/widgets/schedule/schedule_server_backup_view.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_schedule_server_backup_api.dart';
import '../helpers/memory_schedule_storage.dart';
import '../helpers/schedule_screen_harness.dart';

// 서버 백업 탭(schedule.md 4-1, 목업 schedule-backup.html 서버 탭).

final _backupNow = find.byKey(const ValueKey('schedule-server-backup-now'));

List<ScheduleItem> _items() => [
  scheduleItem('a', title: '나리타 공항 도착', startsAt: DateTime(2026, 11, 28, 16)),
];

Future<void> _openServerTab(WidgetTester tester) async {
  ScheduleBackupScreen.open(tester.element(find.byType(ScheduleScreen)));
  await tester.pumpAndSettle();
  await tester.tap(find.text('서버 백업'));
  await tester.pumpAndSettle();
}

bool _enabled(WidgetTester tester, Finder button) =>
    tester.widget<ButtonStyleButton>(button).onPressed != null;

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
    expect(_backupNow, findsNothing);
    expect(server.calls, isEmpty);
  });

  testWidgets('처음 백업은 동의 창을 거치고, 동의하면 서버 목록에 줄이 생긴다', (tester) async {
    final server = FakeScheduleServerBackupApi();
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);
    expect(find.text('서버 백업이 없어요.'), findsOneWidget);

    await tester.tap(_backupNow);
    await tester.pumpAndSettle();
    expect(find.text(ScheduleServerBackupView.consentTitle), findsOneWidget);

    // 동의하지 않으면 아무것도 보내지 않는다.
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(server.calls, isNot(contains('giveConsent')));

    await tester.tap(_backupNow);
    await tester.pumpAndSettle();
    await tester.tap(find.text('동의하고 백업'));
    await tester.pumpAndSettle();

    expect(server.calls, containsAllInOrder(['giveConsent', 'create']));
    expect(find.text('서버에 일정을 백업했어요'), findsOneWidget);
    expect(find.text('되살릴 수 있는 일정 1개'), findsOneWidget);
    expect(find.text('지금 일정이 마지막 서버 백업과 같아요.'), findsOneWidget);
    expect(_enabled(tester, _backupNow), isFalse);
  });

  testWidgets('연결 실패면 이유와 다시 시도를 보이고, 다시 시도하면 목록이 뜬다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(SchedulePayload.encode(ScheduleData(items: _items())));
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
    expect(_enabled(tester, _backupNow), isFalse);

    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('되살릴 수 있는 일정 1개'), findsOneWidget);
  });

  testWidgets('서버 백업에서 고른 일정을 되살린다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(
        SchedulePayload.encode(
          ScheduleData(
            items: [
              scheduleItem(
                'z',
                title: '서버의 일정',
                startsAt: DateTime(2026, 11, 29, 10),
              ),
            ],
          ),
        ),
      );
    final harness = await pumpScheduleScreen(
      tester,
      items: _items(),
      serverBackups: server,
    );
    await _openServerTab(tester);

    await tester.tap(find.text('되살릴 수 있는 일정 1개'));
    await tester.pumpAndSettle();
    expect(find.textContaining('서버 백업 · '), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('schedule-backup-restore')));
    await tester.pumpAndSettle();

    final titles = harness.container
        .read(scheduleProvider)
        .items
        .map((i) => i.title);
    expect(titles, contains('서버의 일정'));
  });

  // 아래는 점검 지적(로그인 직후 불러오기, 다시 불러오기, 원문 실패 줄, 영구 오류 문구) 회귀 테스트.

  String raw(List<ScheduleItem> items) =>
      SchedulePayload.encode(ScheduleData(items: items));

  testWidgets('로그아웃 상태로 탭을 연 뒤 로그인하면 목록을 불러온다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(raw(_items()));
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
    expect(find.text('되살릴 수 있는 일정 1개'), findsOneWidget);
  });

  testWidgets('탭을 연 채 계정이 바뀌면 새 계정의 목록을 불러온다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(raw(_items()));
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
    expect(find.text('되살릴 수 있는 일정 1개'), findsOneWidget);
  });

  testWidgets('서버 탭을 다시 열면 목록을 다시 받고, 받는 동안 이전 목록을 그대로 보인다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(raw(_items()));
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);
    expect(find.text('되살릴 수 있는 일정 1개'), findsOneWidget);

    // 다른 기기에서 백업을 하나 더 만들었다.
    server.seed(
      raw([
        ..._items(),
        scheduleItem('b', title: '호텔', startsAt: DateTime(2026, 11, 28, 18)),
      ]),
    );
    await tester.tap(find.text('기기 백업'));
    await tester.pumpAndSettle();
    final hold = server.holdList = Completer<void>();
    await tester.tap(find.text('서버 백업'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('되살릴 수 있는 일정 1개'), findsOneWidget);

    hold.complete();
    server.holdList = null;
    await tester.pumpAndSettle();
    expect(find.text('되살릴 수 있는 일정 2개'), findsOneWidget);
    expect(find.text('되살릴 수 있는 일정 1개'), findsOneWidget);
  });

  testWidgets('원문을 못 받은 줄은 다시 받기로 다시 내려받는다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(raw(_items()));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.network();
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);

    expect(find.text('인터넷에 연결되지 않아 내용을 받지 못했어요'), findsOneWidget);
    await tester.tap(find.text('다시 받기'));
    await tester.pumpAndSettle();

    expect(find.text('되살릴 수 있는 일정 1개'), findsOneWidget);
    expect(find.text('다시 받기'), findsNothing);
  });

  testWidgets('서버가 읽을 수 없는 백업은 영구 오류로 보이고 다시 받기를 두지 않는다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(raw(_items()));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.status(
      500,
      errorCode: 'SCHEDULE_BACKUP_UNREADABLE',
    );
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);

    expect(find.text('서버에서 내용을 읽을 수 없는 백업이에요'), findsOneWidget);
    expect(find.text('다시 받기'), findsNothing);

    // 상세 화면도 다시 받으라고 하지 않고 삭제를 안내한다.
    await tester.tap(find.text('서버에서 내용을 읽을 수 없는 백업이에요'));
    await tester.pumpAndSettle();
    expect(find.textContaining('필요 없으면 목록에서 삭제할 수 있어요'), findsOneWidget);
  });

  testWidgets('원문을 못 받은 백업을 지울 때는 잃는 일정을 확인할 수 없다고 알린다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(raw(_items()));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.network();
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);

    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();

    expect(find.text('내용을 받지 못한 서버 백업이 있어 잃는 일정을 확인할 수 없어요.'), findsOneWidget);
    expect(find.text('읽을 수 있는 일정이 없는 백업이라 되살릴 내용은 없어요.'), findsNothing);
  });

  testWidgets('남는 백업의 원문을 못 받았으면 잃는 일정 수를 단정하지 않는다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(
        raw([
          scheduleItem('x', title: '서버에만', startsAt: DateTime(2026, 11, 29, 9)),
        ]),
      )
      ..seed(
        raw([
          scheduleItem('x', title: '서버에만', startsAt: DateTime(2026, 11, 29, 9)),
        ]),
      );
    // 먼저 내려받는 최신 백업만 실패한다.
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.network();
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);

    await tester.tap(find.text('삭제').last);
    await tester.pumpAndSettle();

    expect(find.text('내용을 받지 못한 서버 백업이 있어 잃는 일정을 확인할 수 없어요.'), findsOneWidget);
    expect(find.textContaining('이 백업에만 있는 일정'), findsNothing);
  });

  testWidgets('마지막 서버 백업 원문을 못 받았으면 같은지 모른다고 알리고 백업은 켜 둔다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true)
      ..seed(raw(_items()));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.network();
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);

    expect(
      find.text('마지막 서버 백업 내용을 받지 못해 지금 일정과 같은지 확인할 수 없어요.'),
      findsOneWidget,
    );
    expect(_enabled(tester, _backupNow), isTrue);
  });

  Future<void> backupFailsWith(
    WidgetTester tester,
    FakeScheduleServerBackupApi server,
    Object error,
  ) async {
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);
    server.failNext['create'] = error;
    await tester.tap(_backupNow);
    await tester.pumpAndSettle();
  }

  testWidgets('413이면 크기 한도 문구를 보인다', (tester) async {
    await backupFailsWith(
      tester,
      FakeScheduleServerBackupApi(consented: true),
      FakeScheduleServerBackupApi.status(
        413,
        errorCode: 'SCHEDULE_BACKUP_TOO_LARGE',
      ),
    );
    expect(
      find.text('일정이 너무 많아 서버에 백업할 수 없어요. 기기 백업은 쓸 수 있어요'),
      findsOneWidget,
    );
  });

  testWidgets('400 형식 버전 오류면 서버가 형식을 받지 않는다고 보인다', (tester) async {
    await backupFailsWith(
      tester,
      FakeScheduleServerBackupApi(consented: true),
      FakeScheduleServerBackupApi.status(
        400,
        errorCode: 'UNSUPPORTED_SCHEDULE_BACKUP_VERSION',
      ),
    );
    expect(
      find.text('서버가 아직 이 앱의 일정 형식을 받지 않아요. 기기 백업은 쓸 수 있어요'),
      findsOneWidget,
    );
  });

  testWidgets('다른 기기에서 동의를 철회했으면 알리고 다음 백업 때 동의 창을 띄운다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true);
    await pumpScheduleScreen(tester, items: _items(), serverBackups: server);
    await _openServerTab(tester);
    // 탭을 연 뒤 다른 기기에서 서버 백업을 껐다.
    server
      ..consented = false
      ..failNext['create'] = FakeScheduleServerBackupApi.status(
        403,
        errorCode: 'SCHEDULE_BACKUP_CONSENT_REQUIRED',
      );
    await tester.tap(_backupNow);
    await tester.pumpAndSettle();
    expect(find.text('다른 기기에서 서버 백업을 껐어요. 다시 백업하려면 동의해 주세요'), findsOneWidget);

    await tester.tap(_backupNow);
    await tester.pumpAndSettle();
    expect(find.text(ScheduleServerBackupView.consentTitle), findsOneWidget);
  });
}
