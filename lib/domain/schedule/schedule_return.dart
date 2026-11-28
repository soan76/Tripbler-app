import '../../models/schedule/schedule_item.dart';

/// 귀국 일정 규칙(docs/mockups/schedule.md 2-3절 "귀국 표시").
///
/// 귀국 일정은 타임라인 전체에서 하나만 둔다. 면세 화면의 귀국일은 이 일정의 날짜를 따른다.
class ScheduleReturn {
  const ScheduleReturn._();

  /// [items]의 귀국 일정. 없으면 null.
  static ScheduleItem? find(Iterable<ScheduleItem> items) =>
      items.where((i) => i.isReturn).firstOrNull;

  /// 귀국 표시를 하나만 남긴 목록. [keepId] 일정이 귀국 표시를 갖고 있으면 그것을, 아니면
  /// 목록에서 처음 나오는 귀국 일정을 남기고 나머지 표시는 끈다. 바뀐 것이 없으면 [items] 그대로.
  static List<ScheduleItem> keepOne(
    List<ScheduleItem> items, {
    String? keepId,
  }) {
    final keep =
        items.where((i) => i.isReturn && i.id == keepId).firstOrNull ??
        find(items);
    if (keep == null) return items;
    if (!items.any((i) => i.isReturn && i.id != keep.id)) return items;
    return [
      for (final item in items)
        item.id == keep.id ? item : item.withReturn(false),
    ];
  }
}
