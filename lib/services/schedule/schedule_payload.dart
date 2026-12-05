import 'dart:convert';

import '../../domain/schedule/schedule_order.dart';
import '../../domain/schedule/schedule_return.dart';
import '../../models/schedule/schedule_data.dart';
import '../../models/schedule/schedule_item.dart';

/// 일정 저장값의 JSON 형식(설계 2026-12-05 5-1절).
///
/// - 버전 3(지금): `{"version": 3, "items": [...타임라인 순서], "trashed": [...]}`.
/// - 버전 2(예전): `{"version": 2, "items": [...], "archived": [...]}`. 보관함 일정은 새 일정과
///   같은 자리 규칙([ScheduleOrder.insert])으로 타임라인에 넣는다.
/// - 버전 1(예전): `{"version": 1, "items": [...]}`. 날짜·시간 순으로 저장했으므로 그 순서로
///   읽는다.
/// - 버전 1·2 → 3은 손실 없는 이전이라 바뀐 값으로 보지 않는다. 다음 저장에서 버전 3이 된다.
/// - 더 높은 버전은 이 앱이 읽지 못하는 새 형식으로 본다.
///
/// 저장값과 백업 원문을 같은 규칙으로 읽는다.
class SchedulePayload {
  const SchedulePayload._();

  static const int formatVersion = 3;
  static const int archiveVersion = 2;
  static const int legacyVersion = 1;

  static String encode(ScheduleData data) => jsonEncode({
    'version': formatVersion,
    'items': [for (final item in data.items) item.toJson()],
    'trashed': [for (final entry in data.trashed) entry.toJson()],
  });

  /// 서버 기록으로 보내는 원문. 휴지통은 넣지 않는다(설계 8절).
  static String encodeForServer(List<ScheduleItem> items) => jsonEncode({
    'version': formatVersion,
    'items': [for (final item in items) item.toJson()],
  });

  /// [raw]를 읽는다. 형식이 틀린 항목은 버리고 나머지는 살린다. 일정 id는 타임라인과
  /// 휴지통(버전 2는 보관함)을 통틀어 하나만 둔다(앞의 것을 살린다).
  static ScheduleReadResult decode(String raw) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const ScheduleReadResult(
        status: ScheduleReadStatus.corrupt,
        changed: true,
      );
    }
    if (decoded is! Map) {
      return const ScheduleReadResult(
        status: ScheduleReadStatus.corrupt,
        changed: true,
      );
    }
    final version = decoded['version'];
    if (version is int && version > formatVersion) {
      return const ScheduleReadResult(
        status: ScheduleReadStatus.newerVersion,
        changed: true,
      );
    }
    final rawItems = decoded['items'];
    final rawArchived = version == archiveVersion
        ? (decoded['archived'] ?? const [])
        : const [];
    final rawTrashed = version == formatVersion
        ? (decoded['trashed'] ?? const [])
        : const [];
    if ((version != formatVersion &&
            version != archiveVersion &&
            version != legacyVersion) ||
        rawItems is! List ||
        rawArchived is! List ||
        rawTrashed is! List) {
      return const ScheduleReadResult(
        status: ScheduleReadStatus.corrupt,
        changed: true,
      );
    }

    final seen = <String>{};
    var unreadable = 0;
    var changed = false;
    var items = <ScheduleItem>[];
    for (final json in rawItems) {
      final item = ScheduleItem.tryParse(json);
      if (item != null && seen.add(item.id)) {
        items.add(item);
        if (!item.matchesJson(json as Map)) changed = true;
      } else {
        unreadable++;
      }
    }
    if (version == legacyVersion) items.sort(ScheduleItem.compare);
    // 버전 2 보관함: 보관 시각은 버리고 일정만 타임라인으로 옮긴다(잃는 값이 아니다).
    for (final json in rawArchived) {
      final item = ScheduleItem.tryParse(json);
      if (item != null && seen.add(item.id)) {
        items = ScheduleOrder.insert(items, item);
        final rest = {...json as Map}..remove('archivedAt');
        if (!item.matchesJson(rest)) changed = true;
      } else {
        unreadable++;
      }
    }
    final trashed = <TrashedScheduleItem>[];
    for (final json in rawTrashed) {
      final entry = TrashedScheduleItem.tryParse(json);
      if (entry != null && seen.add(entry.item.id)) {
        trashed.add(entry);
        if (!entry.matchesJson(json as Map)) changed = true;
      } else {
        unreadable++;
      }
    }
    // 귀국 표시가 여럿이면(다른 기기·예전 백업) 순서상 처음 것만 남긴다.
    final kept = ScheduleReturn.keepOne(items);
    if (!identical(kept, items)) changed = true;
    return ScheduleReadResult(
      status: ScheduleReadStatus.ok,
      data: ScheduleData(items: kept, trashed: trashed),
      unreadable: unreadable,
      changed: changed || unreadable > 0,
    );
  }
}
