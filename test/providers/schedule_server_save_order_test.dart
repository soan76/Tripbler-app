import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/auth/auth_provider.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_state.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_place_api.dart';
import '../helpers/fake_schedule_server_backup_api.dart';
import '../helpers/memory_schedule_storage.dart';

// 서버에 저장하고 지우기의 순서(설계 5-4): 서버 저장 뒤 기기 저장이 실패하면 다시 지울 때 같은
// 요청 번호를 쓰고, 기기 저장은 서버 목록 다시 불러오기를 기다리지 않는다.

void main() {
  ScheduleItem at(String id, int hour) =>
      scheduleItem(id, startsAt: DateTime(2026, 11, 28, hour));

  late FakeScheduleServerBackupApi server;
  late FakeAuthNotifier auth;
  late MemoryScheduleStorage storage;

  Future<ProviderContainer> ready(List<ScheduleItem> items) async {
    SharedPreferences.setMockInitialValues({});
    server = FakeScheduleServerBackupApi(consented: true);
    auth = FakeAuthNotifier(initiallySignedIn: true);
    storage = MemoryScheduleStorage(items);
    final c = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        scheduleStorageServiceProvider.overrideWithValue(storage),
        scheduleClockProvider.overrideWithValue(
          () => DateTime(2026, 11, 28, 9),
        ),
        authProvider.overrideWith(() => auth),
        authorizedRequestRunnerProvider.overrideWithValue(passThroughRunner),
        scheduleServerBackupApiProvider.overrideWithValue(server),
      ],
    );
    c.listen(scheduleServerBackupProvider, (_, _) {});
    c.listen(scheduleProvider, (_, _) {});
    await pumpEventQueue();
    await c.read(scheduleServerBackupProvider.notifier).load();
    return c;
  }

  /// [ids] 일정을 서버에 저장하고 지운다(확인창의 `서버에 저장하고 지우기`).
  Future<void> saveAndDelete(ProviderContainer c, Set<String> ids) async {
    final schedules = c.read(scheduleProvider.notifier);
    final plan = await schedules.prepareDelete(ids);
    final records = c.read(scheduleServerBackupProvider.notifier);
    await schedules.deleteItems(
      plan,
      saveToServer: () => records.saveRecord(plan.items, consent: true),
    );
  }

  test('서버 저장 뒤 기기 저장이 실패하면 다시 지울 때 같은 요청 번호를 써 기록이 늘지 않는다', () async {
    final c = await ready([at('a', 9), at('b', 10)]);
    storage.failSave = true;

    await expectLater(saveAndDelete(c, {'a', 'b'}), throwsA(anything));
    expect(server.backups, hasLength(1));
    expect(c.read(scheduleProvider).items, hasLength(2));

    await pumpEventQueue();
    storage.failSave = false;
    await saveAndDelete(c, {'a', 'b'});
    await pumpEventQueue();

    expect(server.requestIds, hasLength(2));
    expect(server.requestIds.toSet(), hasLength(1));
    expect(server.backups, hasLength(1));
    expect(c.read(scheduleServerBackupProvider).entries, hasLength(1));
    expect(c.read(scheduleProvider).items, isEmpty);
  });

  test('다른 일정 묶음을 지우면 새 요청 번호로 따로 만든다', () async {
    final c = await ready([at('a', 9), at('b', 10)]);
    storage.failSave = true;
    await expectLater(saveAndDelete(c, {'a', 'b'}), throwsA(anything));
    await pumpEventQueue();
    storage.failSave = false;

    await saveAndDelete(c, {'a'});
    await pumpEventQueue();

    expect(server.requestIds.toSet(), hasLength(2));
    expect(server.backups, hasLength(2));
    expect(c.read(scheduleProvider).items.single.id, 'b');
  });

  test('목록 다시 불러오기가 끝나지 않아도 기기 저장(타임라인에서 빼기)은 끝난다', () async {
    final c = await ready([at('a', 9)]);
    final hold = server.holdList = Completer<void>();

    await saveAndDelete(c, {'a'});

    expect(storage.stored, isEmpty);
    expect(c.read(scheduleProvider).items, isEmpty);
    final pending = c.read(scheduleServerBackupProvider);
    expect(pending.busy, isFalse);
    expect(pending.refreshing, isTrue);

    hold.complete();
    await pumpEventQueue();
    expect(c.read(scheduleServerBackupProvider).refreshing, isFalse);
    expect(c.read(scheduleServerBackupProvider).entries, hasLength(1));
  });

  test('다시 불러오는 중에 로그아웃하면 늦게 온 목록을 반영하지 않는다', () async {
    final c = await ready([at('a', 9)]);
    final hold = server.holdList = Completer<void>();
    await saveAndDelete(c, {'a'});

    auth.signOut();
    await pumpEventQueue();
    hold.complete();
    await pumpEventQueue();

    final s = c.read(scheduleServerBackupProvider);
    expect(s.status, ScheduleServerBackupStatus.signedOut);
    expect(s.entries, isEmpty);
  });

  test('목록 다시 불러오기가 실패해도 기기 저장은 끝나고 목록 실패로만 알린다', () async {
    final c = await ready([at('a', 9)]);
    server.failNext['fetchConsent'] = FakeScheduleServerBackupApi.network();

    await saveAndDelete(c, {'a'});
    await pumpEventQueue();

    expect(storage.stored, isEmpty);
    expect(server.backups, hasLength(1));
    expect(
      c.read(scheduleServerBackupProvider).status,
      ScheduleServerBackupStatus.failed,
    );
  });
}
