import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_state.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';
import 'package:tripbler/services/schedule/schedule_server_backup_api.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_schedule_server_backup_api.dart';
import '../helpers/memory_schedule_storage.dart';
import '../helpers/schedule_server_backup_test_bed.dart';

// 일정 서버 백업 상태(schedule.md 4-1): 로그인·동의·불러오기·만들기·되살리기.
// 겹친 요청·계정 전환은 schedule_server_backup_overlap_test.dart에서 본다.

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

  test('로그인 전에는 서버에 묻지 않는다', () async {
    final c = await ready(signedIn: false);

    await notifier(c).ensureLoaded();

    expect(state(c).status, ScheduleServerBackupStatus.signedOut);
    expect(server.calls, isEmpty);
  });

  test('불러오면 동의 여부와 목록, 백업마다 원문을 읽는다', () async {
    server
      ..consented = true
      ..seed(raw([at('a', 9, title: '센소지')]), deviceLabel: 'iOS');
    final c = await ready();

    await notifier(c).ensureLoaded();

    final s = state(c);
    expect(s.status, ScheduleServerBackupStatus.ready);
    expect(s.consented, isTrue);
    expect(s.entries.single.items.single.title, '센소지');
    expect(server.calls, ['fetchConsent', 'list', 'fetchPayload']);
  });

  test('원문 하나만 못 받으면 그 줄만 원문 없이 두고 목록은 보인다', () async {
    server.seed(raw([at('a', 9)]));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.network();
    final c = await ready();

    await notifier(c).load();

    expect(state(c).status, ScheduleServerBackupStatus.ready);
    expect(state(c).entries.single.read, isNull);
    expect(state(c).entries.single.isReadable, isFalse);
  });

  test('목록을 못 받으면 실패 종류를 구분한다', () async {
    final c = await ready();
    final cases = {
      FakeScheduleServerBackupApi.network():
          ScheduleServerBackupFailure.offline,
      FakeScheduleServerBackupApi.status(503):
          ScheduleServerBackupFailure.unavailable,
      FakeScheduleServerBackupApi.status(429, retry: Duration(seconds: 9)):
          ScheduleServerBackupFailure.rateLimited,
      FakeScheduleServerBackupApi.status(500):
          ScheduleServerBackupFailure.server,
    };
    for (final MapEntry(key: error, value: failure) in cases.entries) {
      server.failNext['list'] = error;
      await notifier(c).load();
      expect(state(c).status, ScheduleServerBackupStatus.failed);
      expect(state(c).failure, failure);
    }
  });

  test('동의하지 않은 계정은 동의 없이 백업하지 못하고, 동의하면 기록한 뒤 만든다', () async {
    final c = await ready(items: [at('a', 9)]);
    await notifier(c).load();

    expect(() => notifier(c).backupNow(), throwsStateError);
    expect(server.calls, isNot(contains('create')));

    await notifier(c).backupNow(consent: true);

    expect(server.calls, containsAllInOrder(['giveConsent', 'create']));
    expect(state(c).consented, isTrue);
    expect(state(c).entries, hasLength(1));
    expect(notifier(c).isSameAsLast(c.read(scheduleProvider)), isTrue);
  });

  test('만들기가 연결 실패면 같은 원문으로 다시 보낼 때 같은 요청 번호를 쓴다', () async {
    server.consented = true;
    final c = await ready(items: [at('a', 9)]);
    await notifier(c).load();
    server.failNext['create'] = FakeScheduleServerBackupApi.network();

    await expectLater(
      notifier(c).backupNow(),
      throwsA(isA<ScheduleServerBackupException>()),
    );
    await notifier(c).backupNow();

    expect(server.requestIds, hasLength(2));
    expect(server.requestIds.toSet(), hasLength(1));
    expect(state(c).entries, hasLength(1));
  });

  test('3개면 가장 오래된 것이 교체 대상이다', () async {
    server.consented = true;
    for (var i = 0; i < 3; i++) {
      server.seed(raw([at('s$i', 9)]));
    }
    final c = await ready(items: [at('a', 10)]);
    await notifier(c).load();

    expect(notifier(c).rotatedOut?.id, 'srv-0');
  });

  test('되살리기는 고른 일정만 더하고 겹치는 id는 새 id로 바꾼다', () async {
    server.seed(raw([at('a', 9, title: '같은 id 다른 일정'), at('b', 11)]));
    final c = await ready(items: [at('a', 8, title: '지금 일정')]);
    await notifier(c).load();
    final id = state(c).entries.single.id;

    final added = await notifier(c).restore(id, {'a', 'b'});

    expect(added, 2);
    final items = c.read(scheduleProvider).items;
    expect(items, hasLength(3));
    expect(items.map((i) => i.id).toSet(), hasLength(3));
  });

  test('지우면 잃는 일정은 남는 서버 백업과 지금 일정에 없는 것만 센다', () async {
    server
      ..seed(raw([at('x', 9, title: '서버에만')]))
      ..seed(raw([at('a', 9)]));
    final c = await ready(items: [at('a', 9)]);
    await notifier(c).load();
    final ids = state(c).entries.map((e) => e.id).toList();

    expect(notifier(c).lostIfDeleted({ids[0]}), isEmpty);
    expect(notifier(c).lostIfDeleted({ids[1]}).single.title, '서버에만');
  });

  test('서버 백업 끄기는 모두 지우고 동의를 철회한다', () async {
    server
      ..consented = true
      ..seed(raw([at('a', 9)]));
    final c = await ready();
    await notifier(c).load();

    await notifier(c).withdraw();

    expect(state(c).consented, isFalse);
    expect(state(c).entries, isEmpty);
  });

  test('다시 받기에 실패하면 마지막 목록을 유지하고 실패를 알린다', () async {
    server
      ..consented = true
      ..seed(raw([at('a', 9)]));
    final c = await ready();
    await notifier(c).ensureLoaded();
    server.failNext['list'] = FakeScheduleServerBackupApi.network();

    await notifier(c).ensureLoaded();

    expect(state(c).status, ScheduleServerBackupStatus.failed);
    expect(state(c).failure, ScheduleServerBackupFailure.offline);
    expect(state(c).entries, hasLength(1));
  });

  test('일정이 서버 한도(1000개)를 넘으면 보내기 전에 막고 동의도 기록하지 않는다', () async {
    final c = await ready(items: [for (var i = 0; i < 1001; i++) at('i$i', 9)]);
    await notifier(c).load();

    await expectLater(
      notifier(c).backupNow(consent: true),
      throwsA(isA<ScheduleServerBackupException>()),
    );
    expect(server.calls, isNot(contains('giveConsent')));
    expect(server.calls, isNot(contains('create')));
  });

  test('서버 오류 코드로 영구 오류를 나눈다', () {
    ScheduleServerBackupFailure of(int status, [String? code]) =>
        scheduleServerBackupFailureOf(
          FakeScheduleServerBackupApi.status(status, errorCode: code),
        );
    expect(
      of(413, 'SCHEDULE_BACKUP_TOO_LARGE'),
      ScheduleServerBackupFailure.tooLarge,
    );
    expect(of(413), ScheduleServerBackupFailure.tooLarge);
    expect(
      of(403, 'SCHEDULE_BACKUP_CONSENT_REQUIRED'),
      ScheduleServerBackupFailure.consentRequired,
    );
    expect(
      of(400, 'UNSUPPORTED_SCHEDULE_BACKUP_VERSION'),
      ScheduleServerBackupFailure.unsupportedVersion,
    );
    expect(
      of(500, 'SCHEDULE_BACKUP_UNREADABLE'),
      ScheduleServerBackupFailure.unreadable,
    );
    expect(of(500), ScheduleServerBackupFailure.server);
  });

  test('원문이 서버가 알려 준 크기 한도를 넘으면 보내기 전에 막는다', () async {
    server = FakeScheduleServerBackupApi(consented: true, maxPayloadBytes: 64);
    final c = await ready(items: [at('a', 9, title: '아주 긴 제목' * 20)]);
    await notifier(c).load();
    expect(state(c).maxPayloadBytes, 64);

    await expectLater(
      notifier(c).backupNow(),
      throwsA(
        isA<ScheduleServerBackupException>().having(
          scheduleServerBackupFailureOf,
          'failure',
          ScheduleServerBackupFailure.tooLarge,
        ),
      ),
    );
    expect(server.calls, isNot(contains('create')));
  });

  test('만들기가 403 동의 필요면 동의 안 함으로 돌린다(다시 불러오기가 실패해도)', () async {
    server.consented = true;
    final c = await ready(items: [at('a', 9)]);
    await notifier(c).load();
    server
      ..failNext['create'] = FakeScheduleServerBackupApi.status(
        403,
        errorCode: 'SCHEDULE_BACKUP_CONSENT_REQUIRED',
      )
      ..failNext['fetchConsent'] = FakeScheduleServerBackupApi.network();

    await expectLater(
      notifier(c).backupNow(),
      throwsA(isA<ScheduleServerBackupException>()),
    );

    expect(state(c).consented, isFalse);
  });

  test('못 받은 원문은 이유를 남기고, 다시 받기는 그 줄만 바꾼다', () async {
    server
      ..seed(raw([at('a', 9)]))
      ..seed(raw([at('b', 9)]));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.status(429);
    final c = await ready();
    await notifier(c).load();
    final unknown = state(c).entries.first;
    expect(unknown.failure, ScheduleServerBackupFailure.rateLimited);
    expect(unknown.canRetry, isTrue);
    expect(state(c).lastContentUnknown, isTrue);
    final payloads = server.calls.where((m) => m == 'fetchPayload').length;

    final updated = await notifier(c).retryDownload(unknown.id);

    expect(updated?.isReadable, isTrue);
    expect(server.calls.where((m) => m == 'fetchPayload').length, payloads + 1);
    expect(state(c).entries.first.isReadable, isTrue);
    expect(state(c).lastContentUnknown, isFalse);
    expect(state(c).busy, isFalse);
  });

  test('서버가 읽지 못하는 백업은 다시 받지 않는다', () async {
    server.seed(raw([at('a', 9)]));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.status(
      500,
      errorCode: 'SCHEDULE_BACKUP_UNREADABLE',
    );
    final c = await ready();
    await notifier(c).load();
    final entry = state(c).entries.single;
    final calls = server.calls.length;

    await notifier(c).retryDownload(entry.id);

    expect(entry.canRetry, isFalse);
    expect(server.calls, hasLength(calls));
  });

  test('원문을 모르는 백업이 있으면 지울 때 잃는 일정을 단정하지 않는다', () async {
    server
      ..seed(raw([at('x', 9, title: '서버에만')]))
      ..seed(raw([at('x', 9, title: '서버에만')]));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.network();
    final c = await ready(items: [at('a', 9)]);
    await notifier(c).load();
    final [newest, oldest] = state(c).entries;

    // 남는 최신 백업의 내용을 몰라 '서버에만'을 잃는다고 단정할 수 없다.
    final keepUnknown = notifier(c).deleteImpact({oldest.id});
    expect(keepUnknown.lost.single.title, '서버에만');
    expect(keepUnknown.uncertain, isTrue);
    // 지우는 백업의 내용을 모른다.
    expect(notifier(c).deleteImpact({newest.id}).uncertain, isTrue);
  });

  test('모든 원문을 받았으면 잃는 일정 셈을 그대로 믿는다', () async {
    server.seed(raw([at('x', 9, title: '서버에만')]));
    final c = await ready(items: [at('a', 9)]);
    await notifier(c).load();

    final impact = notifier(c).deleteImpact({state(c).entries.single.id});

    expect(impact.lost.single.title, '서버에만');
    expect(impact.uncertain, isFalse);
  });
}
