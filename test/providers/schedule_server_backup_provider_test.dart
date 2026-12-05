import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/schedule/schedule_record_label.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';
import 'package:tripbler/models/schedule/schedule_server_backup.dart';
import 'package:tripbler/providers/schedule/schedule_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_provider.dart';
import 'package:tripbler/providers/schedule/schedule_server_backup_state.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';
import 'package:tripbler/services/schedule/schedule_server_backup_api.dart';

import '../helpers/fake_auth_notifier.dart';
import '../helpers/fake_schedule_server_backup_api.dart';
import '../helpers/memory_schedule_storage.dart';
import '../helpers/schedule_server_backup_test_bed.dart';

// 일정 서버 기록 상태(설계 5-3·5-4): 로그인·동의·목록·지연 내려받기·저장·삭제·되살리기.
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

  test('불러오면 동의 여부와 목록만 받고 원문은 내려받지 않는다', () async {
    server
      ..consented = true
      ..seed(
        raw([at('a', 9, title: '센소지')]),
        deviceLabel: 'iOS',
        label: '센소지',
      );
    final c = await ready();

    await notifier(c).ensureLoaded();

    final s = state(c);
    expect(s.status, ScheduleServerBackupStatus.ready);
    expect(s.consented, isTrue);
    final entry = s.entries.single;
    expect(entry.summary.label, '센소지');
    expect(entry.raw, isNull);
    expect(entry.failure, isNull);
    expect(entry.isDownloaded, isFalse);
    expect(server.calls, ['fetchConsent', 'list']);
  });

  test('기록이 50개여도 원문은 하나도 내려받지 않고 가득 참으로 본다', () async {
    server.consented = true;
    for (var i = 0; i < 50; i++) {
      server.seed(raw([at('s$i', 9)]));
    }
    final c = await ready();

    await notifier(c).load();

    expect(state(c).maxBackups, 50);
    expect(state(c).entries, hasLength(50));
    expect(state(c).isFull, isTrue);
    expect(server.calls, isNot(contains('fetchPayload')));
  });

  test('줄을 열면 그 원문만 내려받아 읽는다', () async {
    server
      ..seed(raw([at('a', 9, title: '첫째')]))
      ..seed(raw([at('b', 9, title: '둘째')]));
    final c = await ready();
    await notifier(c).load();
    final [newest, oldest] = state(c).entries;

    final opened = await notifier(c).openEntry(newest.id);

    expect(opened?.isReadable, isTrue);
    expect(opened?.items.single.title, '둘째');
    expect(server.calls.where((m) => m == 'fetchPayload'), hasLength(1));
    expect(state(c).byId(newest.id)?.isDownloaded, isTrue);
    expect(state(c).byId(oldest.id)?.isDownloaded, isFalse);
    expect(state(c).busy, isFalse);

    // 이미 받은 줄은 다시 받지 않는다.
    await notifier(c).openEntry(newest.id);
    expect(server.calls.where((m) => m == 'fetchPayload'), hasLength(1));
  });

  test('원문을 못 받으면 이유를 남기고, 다시 열면 다시 받는다', () async {
    server.seed(raw([at('a', 9)]));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.status(429);
    final c = await ready();
    await notifier(c).load();
    final id = state(c).entries.single.id;

    final failed = await notifier(c).openEntry(id);
    expect(failed?.failure, ScheduleServerBackupFailure.rateLimited);
    expect(failed?.isReadable, isFalse);
    expect(failed?.canRetry, isTrue);

    final updated = await notifier(c).openEntry(id);
    expect(updated?.isReadable, isTrue);
    expect(state(c).entries.single.isReadable, isTrue);
  });

  test('서버가 읽지 못하는 기록은 다시 받지 않는다', () async {
    server.seed(raw([at('a', 9)]));
    server.failNext['fetchPayload'] = FakeScheduleServerBackupApi.status(
      500,
      errorCode: 'SCHEDULE_BACKUP_UNREADABLE',
    );
    final c = await ready();
    await notifier(c).load();
    final id = state(c).entries.single.id;
    final entry = await notifier(c).openEntry(id);
    final calls = server.calls.length;

    await notifier(c).openEntry(id);

    expect(entry?.canRetry, isFalse);
    expect(server.calls, hasLength(calls));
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

  test('동의하지 않은 계정은 동의 없이 저장하지 못하고, 동의하면 기록한 뒤 만든다', () async {
    final c = await ready();
    await notifier(c).load();
    final items = [at('a', 9)];

    expect(() => notifier(c).saveRecord(items), throwsStateError);
    expect(server.calls, isNot(contains('create')));

    await notifier(c).saveRecord(items, consent: true);
    await pumpEventQueue(); // 목록 다시 불러오기는 기다리지 않는다.

    expect(server.calls, containsAllInOrder(['giveConsent', 'create']));
    expect(state(c).consented, isTrue);
    expect(state(c).entries, hasLength(1));
  });

  test('저장하면 휴지통 없는 버전 3 원문과 기록 이름을 보낸다', () async {
    server.consented = true;
    final c = await ready();
    await notifier(c).load();
    final items = [at('a', 9, title: '센소지')];

    await notifier(c).saveRecord(items);
    await pumpEventQueue();

    final sent = server.lastCreate!;
    final payload = jsonDecode(sent.payload) as Map<String, Object?>;
    expect(payload['version'], 3);
    expect(payload.containsKey('trashed'), isFalse);
    expect(sent.payload, SchedulePayload.encodeForServer(items));
    expect(sent.label, ScheduleRecordLabel.of(items));
    expect(sent.label, '센소지 · 11/28');
    expect(state(c).entries.single.summary.label, '센소지 · 11/28');
  });

  test('50개가 차 있으면 보내지 않고 409 한도 예외를 던진다', () async {
    server.consented = true;
    for (var i = 0; i < 50; i++) {
      server.seed(raw([at('s$i', 9)]));
    }
    final c = await ready();
    await notifier(c).load();

    await expectLater(
      notifier(c).saveRecord([at('a', 9)]),
      throwsA(
        isA<ScheduleServerBackupException>()
            .having((e) => e.statusCode, 'status', 409)
            .having(
              (e) => e.code,
              'code',
              ScheduleServerBackupApi.limitReachedCode,
            ),
      ),
    );
    expect(server.calls, isNot(contains('create')));
  });

  test('서버가 409로 가득 찼다고 하면 한도 실패로 나눈다', () async {
    server.consented = true;
    final c = await ready();
    await notifier(c).load();
    server.failNext['create'] = FakeScheduleServerBackupApi.status(
      409,
      errorCode: ScheduleServerBackupApi.limitReachedCode,
    );

    await expectLater(
      notifier(c).saveRecord([at('a', 9)]),
      throwsA(
        isA<ScheduleServerBackupException>().having(
          scheduleServerBackupFailureOf,
          'failure',
          ScheduleServerBackupFailure.limitReached,
        ),
      ),
    );
  });

  test('하나는 하나 삭제로, 여러 개는 여러 개 삭제 한 번으로 지운다', () async {
    server.consented = true;
    for (var i = 0; i < 26; i++) {
      server.seed(raw([at('s$i', 9)]));
    }
    final c = await ready();
    await notifier(c).load();
    final ids = state(c).entries.map((e) => e.id).toList();

    await notifier(c).delete({ids.first});
    expect(server.calls.where((m) => m == 'delete'), hasLength(1));
    expect(server.calls, isNot(contains('deleteMany')));

    final many = ids.skip(1).toSet();
    expect(many, hasLength(25));
    await notifier(c).delete(many);

    expect(server.calls.where((m) => m == 'deleteMany'), hasLength(1));
    expect(server.calls.where((m) => m == 'delete'), hasLength(1));
    expect(server.deleteManyRequests.single.toSet(), many);
    expect(state(c).entries, isEmpty);
  });

  test('여러 개 삭제가 실패하면 예외를 올리고 목록을 다시 불러온다', () async {
    server.consented = true;
    server
      ..seed(raw([at('a', 9)]))
      ..seed(raw([at('b', 9)]));
    final c = await ready();
    await notifier(c).load();
    final ids = state(c).entries.map((e) => e.id).toSet();
    final lists = server.calls.where((m) => m == 'list').length;
    server.failNext['deleteMany'] = FakeScheduleServerBackupApi.status(429);

    await expectLater(
      notifier(c).delete(ids),
      throwsA(isA<ScheduleServerBackupException>()),
    );

    expect(server.calls.where((m) => m == 'list'), hasLength(lists + 1));
    expect(state(c).entries, hasLength(2));
    expect(state(c).busy, isFalse);
  });

  test('만들기가 연결 실패면 같은 원문으로 다시 보낼 때 같은 요청 번호를 쓴다', () async {
    server.consented = true;
    final c = await ready();
    await notifier(c).load();
    server.failNext['create'] = FakeScheduleServerBackupApi.network();
    final items = [at('a', 9)];

    await expectLater(
      notifier(c).saveRecord(items),
      throwsA(isA<ScheduleServerBackupException>()),
    );
    await pumpEventQueue();
    await notifier(c).saveRecord(items);
    await pumpEventQueue();

    expect(server.requestIds, hasLength(2));
    expect(server.requestIds.toSet(), hasLength(1));
    expect(state(c).entries, hasLength(1));
  });

  test('49개에서 서버는 저장했지만 응답이 끊긴 만들기는 50개가 돼도 같은 요청 번호로 다시 보낸다', () async {
    server = _StoredThenOffline(consented: true);
    for (var i = 0; i < 49; i++) {
      server.seed(raw([at('s$i', 9)]));
    }
    final c = await ready();
    await notifier(c).load();
    final items = [at('a', 9)];

    await expectLater(
      notifier(c).saveRecord(items),
      throwsA(isA<ScheduleServerBackupException>()),
    );
    await pumpEventQueue();
    expect(state(c).isFull, isTrue);
    await notifier(c).saveRecord(items);
    await pumpEventQueue();

    expect(server.requestIds, hasLength(2));
    expect(server.requestIds.toSet(), hasLength(1));
    expect(state(c).entries, hasLength(50));
  });

  test('되살리기는 고른 일정만 더하고 겹치는 id는 새 id로 바꾼다', () async {
    server.seed(raw([at('a', 9, title: '같은 id 다른 일정'), at('b', 11)]));
    final c = await ready(items: [at('a', 8, title: '지금 일정')]);
    await notifier(c).load();
    final id = state(c).entries.single.id;
    await notifier(c).openEntry(id);

    final added = await notifier(c).restore(id, {'a', 'b'});

    expect(added, 2);
    final items = c.read(scheduleProvider).items;
    expect(items, hasLength(3));
    expect(items.map((i) => i.id).toSet(), hasLength(3));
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
    final c = await ready();
    await notifier(c).load();

    await expectLater(
      notifier(c).saveRecord([
        for (var i = 0; i < 1001; i++) at('i$i', 9),
      ], consent: true),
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
    expect(
      of(409, 'SCHEDULE_BACKUP_LIMIT_REACHED'),
      ScheduleServerBackupFailure.limitReached,
    );
    expect(of(500), ScheduleServerBackupFailure.server);
  });

  test('원문이 서버가 알려 준 크기 한도를 넘으면 보내기 전에 막는다', () async {
    server = FakeScheduleServerBackupApi(consented: true, maxPayloadBytes: 64);
    final c = await ready();
    await notifier(c).load();
    expect(state(c).maxPayloadBytes, 64);

    await expectLater(
      notifier(c).saveRecord([at('a', 9, title: '아주 긴 제목' * 20)]),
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
    final c = await ready();
    await notifier(c).load();
    server
      ..failNext['create'] = FakeScheduleServerBackupApi.status(
        403,
        errorCode: 'SCHEDULE_BACKUP_CONSENT_REQUIRED',
      )
      ..failNext['fetchConsent'] = FakeScheduleServerBackupApi.network();

    await expectLater(
      notifier(c).saveRecord([at('a', 9)]),
      throwsA(isA<ScheduleServerBackupException>()),
    );

    expect(state(c).consented, isFalse);
  });
}

/// 첫 만들기는 서버에 저장한 뒤 응답이 끊긴다(시간 초과처럼).
class _StoredThenOffline extends FakeScheduleServerBackupApi {
  _StoredThenOffline({super.consented});

  bool _dropped = false;

  @override
  Future<ScheduleServerBackupSummary> create(
    String authorization, {
    required String requestId,
    required int schemaVersion,
    required String payload,
    String? deviceLabel,
    String? label,
  }) async {
    final created = await super.create(
      authorization,
      requestId: requestId,
      schemaVersion: schemaVersion,
      payload: payload,
      deviceLabel: deviceLabel,
      label: label,
    );
    if (_dropped) return created;
    _dropped = true;
    throw FakeScheduleServerBackupApi.network();
  }
}
