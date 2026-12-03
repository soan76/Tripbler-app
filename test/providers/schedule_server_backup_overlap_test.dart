import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_state.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_schedule_server_backup_api.dart';
import '../helpers/memory_schedule_storage.dart';
import '../helpers/schedule_server_backup_test_bed.dart';

// 일정 서버 백업 상태의 겹친 요청과 늦은 응답(schedule.md 4-1): 다시 받기·동작이 서로 덮지 않고,
// 계정이 바뀐 뒤 온 응답은 버린다.

void main() {
  final clock = DateTime(2026, 11, 28, 9);

  ScheduleItem at(String id, int hour, {String? title}) =>
      scheduleItem(id, startsAt: DateTime(2026, 11, 28, hour), title: title);

  String raw(List<ScheduleItem> items) =>
      SchedulePayload.encode(ScheduleData(items: items));

  late FakeScheduleServerBackupApi server;
  late FakeAuthNotifier auth;

  Future<ProviderContainer> ready({
    List<ScheduleItem> items = const [],
    bool signedIn = true,
  }) {
    auth = FakeAuthNotifier(initiallySignedIn: signedIn);
    return scheduleServerBackupContainer(
      server: server,
      auth: auth,
      now: clock,
      items: items,
    );
  }

  ScheduleServerBackupNotifier notifier(ProviderContainer c) =>
      c.read(scheduleServerBackupProvider.notifier);
  ScheduleServerBackupState state(ProviderContainer c) =>
      c.read(scheduleServerBackupProvider);

  setUp(() => server = FakeScheduleServerBackupApi());

  test('로그아웃하면 목록과 원문을 버리고, 늦게 온 응답도 버린다', () async {
    server
      ..consented = true
      ..seed(raw([at('a', 9)]));
    final c = await ready();
    final hold = server.holdList = Completer<void>();
    final loading = notifier(c).load();

    auth.signOut();
    await pumpEventQueue();
    hold.complete();
    await loading;

    expect(state(c).status, ScheduleServerBackupStatus.signedOut);
    expect(state(c).entries, isEmpty);
  });

  test('준비된 뒤 다시 열면 이전 목록을 유지한 채 다시 받고, 겹친 요청은 하나로 모은다', () async {
    server
      ..consented = true
      ..seed(raw([at('a', 9)]));
    final c = await ready();
    await notifier(c).ensureLoaded();
    server.seed(raw([at('b', 10)]));
    final hold = server.holdList = Completer<void>();
    final lists = server.calls.where((m) => m == 'list').length;

    final first = notifier(c).ensureLoaded();
    final second = notifier(c).ensureLoaded();
    await pumpEventQueue();
    expect(state(c).status, ScheduleServerBackupStatus.ready);
    expect(state(c).entries, hasLength(1));

    hold.complete();
    await Future.wait([first, second]);
    expect(server.calls.where((m) => m == 'list').length, lists + 1);
    expect(state(c).entries, hasLength(2));
  });

  test('다시 받는 중에는 백업·삭제·끄기를 직접 불러도 서버에 보내지 않는다', () async {
    server
      ..consented = true
      ..seed(raw([at('a', 9)]));
    final c = await ready(items: [at('b', 10)]);
    await notifier(c).ensureLoaded();
    final id = state(c).entries.single.id;
    final hold = server.holdList = Completer<void>();
    final refreshing = notifier(c).ensureLoaded();
    await pumpEventQueue();
    expect(state(c).refreshing, isTrue);

    await expectLater(notifier(c).backupNow(), throwsStateError);
    await expectLater(notifier(c).delete({id}), throwsStateError);
    await expectLater(notifier(c).withdraw(), throwsStateError);
    expect(state(c).busy, isFalse);

    hold.complete();
    await refreshing;
    expect(server.calls, isNot(contains('create')));
    expect(server.calls, isNot(contains('delete')));
    expect(server.calls, isNot(contains('withdrawConsent')));
    expect(state(c).entries, hasLength(1));
    expect(state(c).busy, isFalse);
  });

  test('동작 중에 불러오기를 불러도 동작이 끝나기 전까지 바쁨을 풀지 않는다', () async {
    server
      ..consented = true
      ..seed(raw([at('a', 9)]));
    final c = await ready();
    await notifier(c).load();
    final id = state(c).entries.single.id;
    final hold = server.holdDelete = Completer<void>();
    final deleting = notifier(c).delete({id});
    await pumpEventQueue();
    expect(state(c).busy, isTrue);

    await notifier(c).load();
    await pumpEventQueue();
    expect(state(c).busy, isTrue);
    expect(state(c).refreshing, isFalse);

    hold.complete();
    await deleting;
    expect(state(c).busy, isFalse);
    expect(state(c).entries, isEmpty);
  });

  test('다시 받는 중에 계정이 바뀌면 늦게 온 원문을 버린다', () async {
    server.seed(raw([at('a', 9)]));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.network();
    final c = await ready();
    await notifier(c).load();
    final id = state(c).entries.single.id;

    final hold = server.holdPayload = Completer<void>();
    final retry = notifier(c).retryDownload(id);
    auth.signOutAndInAtOnce();
    await pumpEventQueue();
    expect(state(c).status, ScheduleServerBackupStatus.idle);
    hold.complete();

    expect(await retry, isNull);
    expect(state(c).status, ScheduleServerBackupStatus.idle);
    expect(state(c).entries, isEmpty);
    expect(state(c).busy, isFalse);
  });
}
