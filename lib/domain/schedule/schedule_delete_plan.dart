import '../../models/schedule/schedule_item.dart';

/// 삭제 확인창에서 사용자가 확인한 일정(설계 2026-12-05 5-2절).
class ScheduleDeletePlan {
  ScheduleDeletePlan({
    required this.currentRaw,
    required List<ScheduleItem> items,
  }) : items = List.unmodifiable(items);

  /// 확인할 때의 타임라인 원문. 지울 때 지금과 다르면 다시 확인한다.
  final String currentRaw;

  /// 지울 일정(타임라인 순서).
  final List<ScheduleItem> items;

  DateTime get firstAt =>
      items.map((i) => i.startsAt).reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime get lastAt =>
      items.map((i) => i.startsAt).reduce((a, b) => a.isAfter(b) ? a : b);
}

/// 확인 후 일정이 바뀌었으면 다시 확인해야 한다.
class ScheduleDeleteChanged implements Exception {
  const ScheduleDeleteChanged();
}
