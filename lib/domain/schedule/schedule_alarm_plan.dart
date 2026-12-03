import '../../models/schedule/schedule_item.dart';
import '../../services/schedule/schedule_notification_service.dart';

/// 일정 하나를 기기 알림 예약으로 바꾸는 규칙(docs/mockups/schedule.md 3-3절).
abstract final class ScheduleAlarmPlan {
  /// 알림 예약에 영향을 주는 값. 이것이 같으면 다시 예약하지 않는다.
  static String signature(ScheduleItem item) => [
    item.startsAt.toIso8601String(),
    item.alarm.name,
    item.alarmMode.name,
    item.title,
    item.place?.name ?? '',
  ].join('\u0000');

  /// [item]의 알림 예약. 알림이 없으면 null.
  static ScheduleAlarmRequest? requestFor(ScheduleItem item) {
    final minutes = item.alarm.minutesBefore;
    final at = item.alarm.alertAt(item.startsAt);
    if (minutes == null || at == null) return null;
    final hour = item.startsAt.hour.toString().padLeft(2, '0');
    final minute = item.startsAt.minute.toString().padLeft(2, '0');
    final when = minutes == 0 ? '지금 시작해요' : '${_duration(minutes)} 뒤 시작해요';
    final place = item.place?.name;
    return ScheduleAlarmRequest(
      id: ScheduleAlarmRequest.notificationIdFor(item.id),
      at: at,
      title: '$hour:$minute ${item.title}',
      body: place == null ? when : '$when · $place',
      mode: item.alarmMode,
    );
  }

  static String _duration(int minutes) =>
      minutes % 60 == 0 ? '${minutes ~/ 60}시간' : '$minutes분';
}
