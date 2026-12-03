import 'dart:convert';

import '../../models/schedule/schedule_data.dart';
import '../../models/schedule/schedule_item.dart';

/// 전체 삭제 확인창에서 사용자가 확인한 일정·백업 상태와 복구 가능 여부.
class ScheduleDeletePlan {
  ScheduleDeletePlan({
    required this.currentRaw,
    required this.backupSignature,
    required List<ScheduleItem> items,
    required List<ScheduleItem> unbacked,
    this.replacedBackupAt,
  }) : items = List.unmodifiable(items),
       unbacked = List.unmodifiable(unbacked);

  final String currentRaw;
  final String backupSignature;
  final List<ScheduleItem> items;
  final List<ScheduleItem> unbacked;
  final DateTime? replacedBackupAt;

  DateTime get firstAt =>
      items.map((i) => i.startsAt).reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime get lastAt =>
      items.map((i) => i.startsAt).reduce((a, b) => a.isAfter(b) ? a : b);

  /// 같은 id라도 메모·장소·알림 등의 현재 값이 다르면 백업되지 않은 것으로 본다.
  /// 현재 복원 화면은 백업의 타임라인 항목만 제공하므로 보관함 항목은 세지 않는다.
  static List<ScheduleItem> findUnbacked(
    List<ScheduleItem> items,
    Iterable<ScheduleData> backups,
  ) {
    final saved = {
      for (final data in backups)
        for (final item in data.items) jsonEncode(item.toJson()),
    };
    return items.where((i) => !saved.contains(jsonEncode(i.toJson()))).toList();
  }
}

/// 확인 후 일정이나 백업이 바뀌었으면 다시 확인해야 한다.
class ScheduleDeleteChanged implements Exception {
  const ScheduleDeleteChanged();
}
