import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_state.dart';
import 'package:tripbler/screens/schedule_screen.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';
import 'package:tripbler/widgets/schedule/schedule_delete_all_action.dart';
import 'package:tripbler/widgets/schedule/schedule_alarm_field.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/widgets/schedule/schedule_server_backup_view.dart';
import 'package:tripbler/widgets/schedule/schedule_trash_confirm_dialog.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_place_api.dart';
import '../helpers/fake_schedule_server_backup_api.dart';
import '../helpers/memory_schedule_storage.dart';

// 전체 삭제 확인창(설계 2026-12-05 5-2·5-4): 휴지통으로 옮기기 또는 서버에 저장하고 지우기.

final _deleteAll = find.byKey(const ValueKey('schedule-delete-all'));
final _saveServer = find.byKey(const ValueKey('schedule-trash-save-server'));
final _confirm = find.byKey(const ValueKey('schedule-confirm-trash'));

void main() {
  final item = scheduleItem('a', startsAt: DateTime(2026, 12, 1));
  Future<MemoryScheduleStorage> pump(
    WidgetTester tester, {
    bool empty = false,
    bool fail = false,
    bool small = false,
    List<ScheduleItem>? items,
    FakeScheduleServerBackupApi? server,
    bool signedIn = true,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = small
        ? const Size(320, 640)
        : const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final storage = MemoryScheduleStorage(items ?? (empty ? [] : [item]))
      ..failLoad = fail;
    final c = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        scheduleStorageServiceProvider.overrideWithValue(storage),
        authProvider.overrideWith(
          () => FakeAuthNotifier(initiallySignedIn: signedIn),
        ),
        authorizedRequestRunnerProvider.overrideWithValue(passThroughRunner),
        scheduleServerBackupApiProvider.overrideWithValue(
          server ?? FakeScheduleServerBackupApi(),
        ),
      ],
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

  Future<void> openConfirm(WidgetTester tester) async {
    await tester.tap(_deleteAll);
    await tester.pumpAndSettle();
  }

  bool saveServerEnabled(WidgetTester tester) =>
      tester.widget<CheckboxListTile>(_saveServer).onChanged != null;

  final two = [
    scheduleItem('a', title: '오사카성', startsAt: DateTime(2026, 12, 1, 9)),
    scheduleItem('b', title: '도톤보리', startsAt: DateTime(2026, 12, 3, 18)),
  ];

  testWidgets('개수·기간을 확인한 뒤 모두 휴지통으로 옮기고 빈 화면으로(서버에 보내지 않음)', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true);
    final storage = await pump(tester, items: two, server: server);
    await openConfirm(tester);
    expect(find.text(ScheduleTrashConfirm.allTitle(2)), findsOneWidget);
    expect(
      find.text('12월 1일 (화) · 오전 9:00\n~ 12월 3일 (목) · 오후 6:00'),
      findsOneWidget,
    );
    expect(tester.widget<CheckboxListTile>(_saveServer).value, isFalse);
    expect(saveServerEnabled(tester), isTrue);
    expect(find.text(ScheduleTrashConfirm.trashText), findsOneWidget);
    expect(find.widgetWithText(TextButton, '휴지통으로 옮기기'), findsOneWidget);

    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    expect(storage.stored, isEmpty);
    expect(storage.trashed.map((t) => t.item.id), ['a', 'b']);
    expect(server.calls, isNot(contains('create')));
    expect(server.calls, isNot(contains('giveConsent')));
    expect(find.text(ScheduleScreen.emptyMessage), findsOneWidget);
    expect(tester.widget<IconButton>(_deleteAll).onPressed, isNull);
  });

  testWidgets('서버에 저장하기를 켜면 안내와 버튼이 바뀌고, 성공하면 지운 일정만 서버에 남고 휴지통에는 없다', (
    tester,
  ) async {
    final server = FakeScheduleServerBackupApi(consented: true);
    final storage = await pump(tester, items: two, server: server);
    await openConfirm(tester);
    await tester.tap(_saveServer);
    await tester.pumpAndSettle();
    expect(find.text(ScheduleTrashConfirm.serverText), findsOneWidget);
    expect(find.text(ScheduleTrashConfirm.trashText), findsNothing);
    expect(find.widgetWithText(TextButton, '서버에 저장하고 지우기'), findsOneWidget);

    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    expect(server.backups, hasLength(1));
    expect(server.lastCreate!.payload, SchedulePayload.encodeForServer(two));
    expect(server.calls, isNot(contains('giveConsent')));
    expect(storage.stored, isEmpty);
    expect(storage.trashed, isEmpty);
  });

  testWidgets('동의 전이면 동의 창을 먼저 띄우고, 동의하지 않으면 지우지 않고 확인창으로 돌아간다', (
    tester,
  ) async {
    final server = FakeScheduleServerBackupApi();
    final storage = await pump(tester, server: server);
    await openConfirm(tester);
    await tester.tap(_saveServer);
    await tester.pumpAndSettle();
    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    expect(find.text(ScheduleTrashConfirm.consentTitle), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '취소').last);
    await tester.pumpAndSettle();
    expect(find.text(ScheduleTrashConfirm.consentTitle), findsNothing);
    expect(find.text(ScheduleTrashConfirm.allTitle(1)), findsOneWidget);
    expect(storage.stored.single.id, 'a');
    expect(server.calls, isNot(contains('giveConsent')));
    expect(server.calls, isNot(contains('create')));

    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '동의하고 저장'));
    await tester.pumpAndSettle();
    expect(server.calls, containsAllInOrder(['giveConsent', 'create']));
    expect(server.backups, hasLength(1));
    expect(storage.stored, isEmpty);
    expect(storage.trashed, isEmpty);
  });

  testWidgets('서버 저장이 연결 실패면 일정을 그대로 두고 4-1 오류 문구를 알린다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true);
    final storage = await pump(tester, server: server);
    server.failNext['create'] = FakeScheduleServerBackupApi.network();
    await openConfirm(tester);
    await tester.tap(_saveServer);
    await tester.pumpAndSettle();
    await tester.tap(_confirm);
    await tester.pumpAndSettle();

    expect(
      find.text(
        ScheduleTrashConfirm.serverFailureText(
          FakeScheduleServerBackupApi.network(),
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.text('인터넷에 연결되지 않아 서버에 저장하지 못했어요. 일정은 지우지 않았어요'),
      findsOneWidget,
    );
    expect(storage.stored.single.id, 'a');
    expect(storage.trashed, isEmpty);
    expect(storage.saveCount, 0);
  });

  testWidgets('서버 저장 뒤 기기 저장이 실패하면 서버에는 저장됐다고 알리고, 다시 지워도 기록이 늘지 않는다', (
    tester,
  ) async {
    final server = FakeScheduleServerBackupApi(consented: true);
    final storage = await pump(tester, items: two, server: server);
    storage.failSave = true;
    Future<void> saveAndDelete() async {
      await openConfirm(tester);
      await tester.tap(_saveServer);
      await tester.pumpAndSettle();
      await tester.tap(_confirm);
      await tester.pumpAndSettle();
    }

    await saveAndDelete();
    expect(
      find.text(ScheduleTrashConfirm.serverSavedLocalFailedText),
      findsOneWidget,
    );
    expect(server.backups, hasLength(1));
    expect(storage.stored, hasLength(2));

    storage.failSave = false;
    await saveAndDelete();
    expect(server.requestIds, hasLength(2));
    expect(server.requestIds.toSet(), hasLength(1));
    expect(server.backups, hasLength(1));
    expect(storage.stored, isEmpty);
    expect(find.text('일정 2개를 서버에 저장하고 지웠어요'), findsOneWidget);
  });

  testWidgets('로그아웃이면 칸을 끄고 로그인 안내를 보이며 서버에 묻지 않는다', (tester) async {
    final server = FakeScheduleServerBackupApi();
    await pump(tester, server: server, signedIn: false);
    await openConfirm(tester);
    expect(saveServerEnabled(tester), isFalse);
    expect(find.text(ScheduleTrashConfirm.signedOutText), findsOneWidget);
    expect(server.calls, isEmpty);
  });

  testWidgets('서버 기록이 가득 찼으면 칸을 끄고 가득 참 문구를 보인다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true);
    for (var i = 0; i < 50; i++) {
      server.seed(SchedulePayload.encode(ScheduleData(items: [item])));
    }
    await pump(tester, server: server);
    await openConfirm(tester);
    expect(saveServerEnabled(tester), isFalse);
    expect(find.text(ScheduleServerBackupView.fullText), findsOneWidget);
  });

  testWidgets('칸을 켠 뒤 서버가 가득 차면 칸이 꺼지고 휴지통 안내로 돌아가며, 다시 켜지지 않는다', (
    tester,
  ) async {
    final server = FakeScheduleServerBackupApi(consented: true);
    for (var i = 0; i < 49; i++) {
      server.seed(SchedulePayload.encode(ScheduleData(items: [item])));
    }
    final storage = await pump(tester, server: server);
    await openConfirm(tester);
    await tester.tap(_saveServer);
    await tester.pumpAndSettle();
    expect(find.text(ScheduleTrashConfirm.serverButton), findsOneWidget);

    // 다른 기기에서 기록을 하나 더 만들어 다시 받으면 가득 찬다.
    server.seed(SchedulePayload.encode(ScheduleData(items: [item])));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ScheduleScreen)),
    );
    await container.read(scheduleServerBackupProvider.notifier).load();
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(_saveServer).value, isFalse);
    expect(saveServerEnabled(tester), isFalse);
    expect(find.text(ScheduleServerBackupView.fullText), findsOneWidget);
    expect(find.text(ScheduleTrashConfirm.trashButton), findsOneWidget);

    // 하나를 지워 다시 쓸 수 있게 돼도 칸은 저절로 켜지지 않는다.
    server.backups.removeAt(0);
    await container.read(scheduleServerBackupProvider.notifier).load();
    await tester.pumpAndSettle();
    expect(saveServerEnabled(tester), isTrue);
    expect(tester.widget<CheckboxListTile>(_saveServer).value, isFalse);
    expect(find.text(ScheduleTrashConfirm.trashText), findsOneWidget);
    expect(storage.stored.single.id, 'a');
    expect(server.calls, isNot(contains('create')));
  });

  testWidgets('서버 목록을 불러오지 못하면 칸을 끄고 이유를 보인다', (tester) async {
    final server = FakeScheduleServerBackupApi(consented: true);
    server.failNext['fetchConsent'] = FakeScheduleServerBackupApi.network();
    await pump(tester, server: server);
    await openConfirm(tester);
    expect(saveServerEnabled(tester), isFalse);
    expect(
      find.text(
        ScheduleServerBackupView.loadFailureTitle(
          ScheduleServerBackupFailure.offline,
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('작은 화면 큰 글자에서 확인창 스크롤·취소 가능, 원본 유지', (tester) async {
    final storage = await pump(tester, small: true);
    await openConfirm(tester);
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
