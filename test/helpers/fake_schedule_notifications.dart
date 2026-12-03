import 'package:tripbler/services/schedule/schedule_notification_service.dart';

/// 기기 알림 서비스 대역. 권한·예약 실패를 테스트가 정하고, 예약 내역을 기억한다.
class FakeScheduleNotifications extends ScheduleNotificationService {
  FakeScheduleNotifications({
    this.permission = ScheduleAlarmPermission.granted,
    this.permissionAfterRequest,
  });

  /// [check]가 돌려줄 권한.
  ScheduleAlarmPermission permission;

  /// 정하면 [request] 뒤 권한이 이 값으로 바뀐다(시스템 창에서 허용·거부한 것처럼).
  ScheduleAlarmPermission? permissionAfterRequest;

  bool failSchedule = false;
  bool failCancel = false;
  bool failPending = false;

  /// 예약·취소 호출 순서("schedule:번호", "cancel:번호").
  final List<String> calls = [];

  /// [scheduleLimit]으로 돌려줄 기기 예약 한도.
  int? limit;

  @override
  int? get scheduleLimit => limit;

  /// 기기에 예약된 알림(번호 → 요청).
  final Map<int, ScheduleAlarmRequest> pending = {};

  int requestCount = 0;
  int scheduleCount = 0;
  int cancelCount = 0;
  final List<ScheduleAlarmPermission> openedSettings = [];

  @override
  Future<ScheduleAlarmPermission> check() async => permission;

  @override
  Future<ScheduleAlarmPermission> request() async {
    requestCount++;
    final next = permissionAfterRequest;
    if (next != null) permission = next;
    return permission;
  }

  @override
  Future<void> openSettings(ScheduleAlarmPermission permission) async {
    openedSettings.add(permission);
  }

  @override
  Future<void> schedule(ScheduleAlarmRequest request) async {
    scheduleCount++;
    calls.add('schedule:${request.id}');
    if (failSchedule) throw StateError('schedule');
    pending[request.id] = request;
  }

  @override
  Future<void> cancel(int id) async {
    cancelCount++;
    calls.add('cancel:$id');
    if (failCancel) throw StateError('cancel');
    pending.remove(id);
  }

  @override
  Future<Set<int>> pendingIds() async {
    if (failPending) throw StateError('pending');
    return pending.keys.toSet();
  }
}
