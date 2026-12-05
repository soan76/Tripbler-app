import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tripbler/services/schedule/schedule_server_backup_api.dart';

// 일정 서버 백업 API 계약(backend/docs/schedule-backup-api.md)을 앱 쪽에서 확인한다.

void main() {
  const auth = 'Bearer test-access-token';

  ScheduleServerBackupApi api(
    Future<http.Response> Function(http.Request) handler,
  ) => ScheduleServerBackupApi(client: MockClient(handler));

  test('목록은 새 것부터 받고 형식이 틀린 항목은 버린다', () async {
    final service = api((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/v1/schedule-backups');
      expect(request.headers['Authorization'], auth);
      return http.Response(
        jsonEncode({
          'maxBackups': 3,
          'maxPayloadBytes': 4096,
          'backups': [
            {
              'backupId': 'b1',
              'createdAt': '2026-12-03T10:00:00Z',
              'schemaVersion': 2,
              'itemCount': 12,
              'archivedCount': 1,
              'sizeBytes': 100,
              'deviceLabel': 'Android',
            },
            {'backupId': 'broken'},
          ],
        }),
        200,
      );
    });

    final list = await service.list(auth);

    expect(list.maxBackups, 3);
    expect(list.maxPayloadBytes, 4096);
    expect(list.backups.single.id, 'b1');
    expect(list.backups.single.itemCount, 12);
    expect(list.backups.single.deviceLabel, 'Android');
    expect(list.backups.single.createdAt.isUtc, isFalse);
  });

  test('만들기는 원문 문자열을 그대로 보내고 기기 종류가 없으면 넣지 않는다', () async {
    late Map<String, Object?> sent;
    final service = api((request) async {
      expect(request.method, 'POST');
      sent = jsonDecode(request.body) as Map<String, Object?>;
      return http.Response(
        jsonEncode({
          'backup': {
            'backupId': 'b2',
            'createdAt': '2026-12-03T10:00:00Z',
            'schemaVersion': 2,
            'itemCount': 1,
            'archivedCount': 0,
          },
          'replacedBackupId': null,
        }),
        201,
      );
    });
    const payload = '{"version":2,"items":[{"title":"루브르"}]}';

    final created = await service.create(
      auth,
      requestId: 'req-1',
      schemaVersion: 2,
      payload: payload,
    );

    expect(created.id, 'b2');
    expect(sent, {
      'requestId': 'req-1',
      'schemaVersion': 2,
      'payload': payload,
    });
  });

  test('429는 Retry-After를, 오류 본문은 code를 담는다', () async {
    final service = api(
      (_) async => http.Response(
        jsonEncode({'code': 'TOO_MANY_REQUESTS', 'message': 'x'}),
        429,
        headers: {'retry-after': '42'},
      ),
    );

    await expectLater(
      service.list(auth),
      throwsA(
        isA<ScheduleServerBackupException>()
            .having((e) => e.statusCode, 'status', 429)
            .having((e) => e.code, 'code', 'TOO_MANY_REQUESTS')
            .having((e) => e.retryAfter, 'retry', const Duration(seconds: 42)),
      ),
    );
  });

  test('연결 실패는 네트워크 오류다', () async {
    final service = api((_) => throw http.ClientException('down'));

    await expectLater(
      service.fetchPayload(auth, 'b1'),
      throwsA(
        isA<ScheduleServerBackupException>().having(
          (e) => e.isNetworkError,
          'network',
          isTrue,
        ),
      ),
    );
  });

  test('내려받기는 backupId를 경로 조각으로 넣는다', () async {
    final service = api((request) async {
      expect(request.url.pathSegments, [
        'api',
        'v1',
        'schedule-backups',
        'a/b',
      ]);
      return http.Response(jsonEncode({'payload': '{"version":2}'}), 200);
    });

    expect(await service.fetchPayload(auth, 'a/b'), '{"version":2}');
  });

  test('동의는 지금 문구 버전으로 기록한다', () async {
    final service = api((request) async {
      expect(request.method, 'PUT');
      expect(jsonDecode(request.body), {
        'consentVersion': ScheduleServerBackupApi.consentVersion,
      });
      return http.Response(jsonEncode({'consented': true}), 200);
    });

    await service.giveConsent(auth);
  });

  test('요청 번호는 UUID v4 형식이고 매번 다르다', () {
    final a = ScheduleServerBackupApi.newRequestId();
    final b = ScheduleServerBackupApi.newRequestId();
    final v4 = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    expect(v4.hasMatch(a), isTrue);
    expect(a, isNot(b));
  });

  Map<String, Object?> summaryJson(String id, {Object? label}) => {
    'backupId': id,
    'createdAt': '2026-12-03T10:00:00Z',
    'schemaVersion': 3,
    'itemCount': 1,
    'archivedCount': 0,
    'label': label,
  };

  // 한글이 든 본문은 UTF-8 바이트로 돌려준다(서버 응답과 같게).
  http.Response utf8Json(Object body, int status) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status);

  test('목록의 기록 이름을 읽고, 없거나 문자열이 아니면 null로 둔다', () async {
    final service = api(
      (_) async => utf8Json({
        'maxBackups': 50,
        'backups': [
          summaryJson('b1', label: '오사카 · 3/2~3/5'),
          summaryJson('b2'),
          summaryJson('b3', label: 42),
        ],
      }, 200),
    );

    final list = await service.list(auth);

    expect(list.backups.map((b) => b.id), ['b1', 'b2', 'b3']);
    expect(list.backups.map((b) => b.label), ['오사카 · 3/2~3/5', null, null]);
  });

  test('만들기는 기록 이름을 함께 보낸다', () async {
    late Map<String, Object?> sent;
    final service = api((request) async {
      sent = jsonDecode(request.body) as Map<String, Object?>;
      return utf8Json({'backup': summaryJson('b1', label: '교토 · 3/2')}, 201);
    });

    final created = await service.create(
      auth,
      requestId: 'req-1',
      schemaVersion: 3,
      payload: '{"version":3,"items":[]}',
      label: '교토 · 3/2',
    );

    expect(sent['label'], '교토 · 3/2');
    expect(created.label, '교토 · 3/2');
  });

  test('50개가 차서 409면 한도 코드를 담는다', () async {
    final service = api(
      (_) async => http.Response(
        jsonEncode({'code': 'SCHEDULE_BACKUP_LIMIT_REACHED', 'message': 'x'}),
        409,
      ),
    );

    await expectLater(
      service.create(
        auth,
        requestId: 'req-1',
        schemaVersion: 3,
        payload: '{"version":3,"items":[]}',
      ),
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
  });

  test('여러 개 삭제는 한 번의 POST로 보내고 지운 id를 돌려준다', () async {
    final requests = <http.Request>[];
    final service = api((request) async {
      requests.add(request);
      return http.Response(
        jsonEncode({
          'deletedIds': ['b1'],
        }),
        200,
      );
    });

    final deleted = await service.deleteMany(auth, ['b1', 'b2']);

    expect(deleted, ['b1']);
    final request = requests.single;
    expect(request.method, 'POST');
    expect(request.url.path, '/api/v1/schedule-backups/delete');
    expect(request.headers['Authorization'], auth);
    expect(jsonDecode(request.body), {
      'backupIds': ['b1', 'b2'],
    });
  });

  test('여러 개 삭제가 429면 예외를 던진다', () async {
    final service = api(
      (_) async => http.Response(
        jsonEncode({'code': 'TOO_MANY_REQUESTS'}),
        429,
        headers: {'retry-after': '30'},
      ),
    );

    await expectLater(
      service.deleteMany(auth, ['b1', 'b2']),
      throwsA(
        isA<ScheduleServerBackupException>()
            .having((e) => e.statusCode, 'status', 429)
            .having((e) => e.retryAfter, 'retry', const Duration(seconds: 30)),
      ),
    );
  });

  test('여러 개 삭제 응답에 deletedIds가 없으면 형식 오류다', () async {
    final service = api((_) async => http.Response(jsonEncode({}), 200));

    await expectLater(
      service.deleteMany(auth, ['b1', 'b2']),
      throwsA(isA<ScheduleServerBackupException>()),
    );
  });
}
