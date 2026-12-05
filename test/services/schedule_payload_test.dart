import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/schedule/schedule_data.dart';
import 'package:tripbler/services/schedule/schedule_payload.dart';

import '../helpers/memory_schedule_storage.dart';

void main() {
  final a = scheduleItem('a', startsAt: DateTime(2026, 12, 5, 9));
  final b = scheduleItem('b', startsAt: DateTime(2026, 12, 5, 8));
  final c = scheduleItem('c', startsAt: DateTime(2026, 12, 6, 9));

  group('버전 3', () {
    test('일정과 휴지통을 그대로 다시 읽는다', () {
      final trashedAt = DateTime(2026, 12, 4, 10, 30);
      final raw = SchedulePayload.encode(
        ScheduleData(
          items: [c, a],
          trashed: [TrashedScheduleItem(item: b, trashedAt: trashedAt)],
        ),
      );
      expect(jsonDecode(raw)['version'], 3);

      final read = SchedulePayload.decode(raw);
      expect(read.status, ScheduleReadStatus.ok);
      expect(read.data.items.map((i) => i.id), ['c', 'a']);
      expect(read.data.trashed.single.item.id, 'b');
      expect(read.data.trashed.single.trashedAt, trashedAt);
      expect(read.changed, isFalse);
      expect(read.unreadable, 0);
    });

    test('서버로 보내는 원문은 휴지통 없이 버전 3이다', () {
      final json =
          jsonDecode(SchedulePayload.encodeForServer([a]))
              as Map<String, Object?>;
      expect(json['version'], 3);
      expect(json.containsKey('trashed'), isFalse);
      expect((json['items'] as List).single, a.toJson());
    });

    test('일정 id는 타임라인과 휴지통을 통틀어 하나만 둔다', () {
      final raw = jsonEncode({
        'version': 3,
        'items': [a.toJson()],
        'trashed': [
          {...a.toJson(), 'trashedAt': '2026-12-01T00:00:00.000'},
        ],
      });
      final read = SchedulePayload.decode(raw);
      expect(read.data.items.single.id, 'a');
      expect(read.data.trashed, isEmpty);
      expect(read.unreadable, 1);
    });
  });

  group('예전 버전', () {
    test('버전 2의 보관함 일정은 새 일정 자리 규칙으로 타임라인에 넣는다', () {
      final raw = jsonEncode({
        'version': 2,
        'items': [a.toJson()],
        'archived': [
          {...b.toJson(), 'archivedAt': '2026-11-30T09:00:00.000'},
        ],
      });
      final read = SchedulePayload.decode(raw);
      expect(read.status, ScheduleReadStatus.ok);
      expect(read.data.items.map((i) => i.id), ['b', 'a']);
      expect(read.data.trashed, isEmpty);
      expect(read.changed, isFalse, reason: '손실 없는 이전');
      expect(read.unreadable, 0);
    });

    test('버전 2 보관함 id가 타임라인과 겹치면 타임라인 것을 살린다', () {
      final raw = jsonEncode({
        'version': 2,
        'items': [a.toJson()],
        'archived': [
          {
            ...a.toJson(),
            'title': '다른 제목',
            'archivedAt': '2026-11-30T09:00:00.000',
          },
        ],
      });
      final read = SchedulePayload.decode(raw);
      expect(read.data.items.single.title, a.title);
      expect(read.unreadable, 1);
    });

    test('버전 1은 날짜순으로 읽고 바뀐 값으로 보지 않는다', () {
      final raw = jsonEncode({
        'version': 1,
        'items': [c.toJson(), a.toJson()],
      });
      final read = SchedulePayload.decode(raw);
      expect(read.data.items.map((i) => i.id), ['a', 'c']);
      expect(read.changed, isFalse);
    });

    test('버전 4는 새 버전으로 본다', () {
      final read = SchedulePayload.decode('{"version":4,"items":[]}');
      expect(read.status, ScheduleReadStatus.newerVersion);
    });
  });

  group('TrashedScheduleItem.isExpired', () {
    final trashedAt = DateTime(2026, 11, 1, 12);
    final entry = TrashedScheduleItem(item: a, trashedAt: trashedAt);

    test('30일 정각이면 만료, 1초 전이면 아직', () {
      expect(entry.isExpired(trashedAt.add(const Duration(days: 30))), isTrue);
      expect(
        entry.isExpired(
          trashedAt.add(const Duration(days: 30) - const Duration(seconds: 1)),
        ),
        isFalse,
      );
    });

    test('지운 시각이 지금보다 미래면 만료가 아니다', () {
      expect(
        entry.isExpired(trashedAt.subtract(const Duration(days: 1))),
        isFalse,
      );
    });
  });
}
