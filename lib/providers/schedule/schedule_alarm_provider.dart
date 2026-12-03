import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/schedule/schedule_alarm_plan.dart';
import '../../models/schedule/schedule_item.dart';
import '../../services/schedule/schedule_notification_service.dart';
import 'schedule_provider.dart';

/// 기기 알림 서비스. 테스트에서 바꾼다.
final scheduleNotificationServiceProvider =
    Provider<ScheduleNotificationService>((_) => ScheduleNotificationService());

/// 일정 하나의 알림 예약 결과(docs/mockups/schedule.md 4절 `alarmStatus`).
enum ScheduleAlarmStatus {
  /// 알림 없음.
  off,

  /// 기기에 예약함.
  scheduled,

  /// 권한이 없어 예약하지 않음("알림 미예약 · 권한 필요").
  denied,

  /// 예약하다 실패함("알림 예약에 실패했어요").
  failed,

  /// 알림 시각이 이미 지남.
  passed,

  /// 기기 예약 개수 한도를 넘어 아직 예약하지 않음. 가까운 알림이 지나거나 지워지면
  /// 다음 맞춤 때 예약한다("알림 예약 대기").
  waiting,
}

@immutable
class ScheduleAlarmState {
  const ScheduleAlarmState({
    this.permission,
    this.statuses = const {},
    this.cancelFailed = false,
  });

  /// 마지막으로 확인한 권한. 아직 확인하지 못했으면 null.
  final ScheduleAlarmPermission? permission;

  /// 일정 id별 예약 결과. 타임라인 일정만 있다.
  final Map<String, ScheduleAlarmStatus> statuses;

  /// 지운 일정이나 해제한 알림의 기기 예약을 취소하지 못했거나 남은 예약을 확인하지
  /// 못해, 그 알림이 울릴 수 있다.
  final bool cancelFailed;

  ScheduleAlarmStatus? statusOf(String id) => statuses[id];

  bool get needsPermission =>
      permission != null && permission != ScheduleAlarmPermission.granted;

  @override
  bool operator ==(Object other) =>
      other is ScheduleAlarmState &&
      other.permission == permission &&
      other.cancelFailed == cancelFailed &&
      mapEquals(other.statuses, statuses);

  @override
  int get hashCode => Object.hash(
    permission,
    cancelFailed,
    Object.hashAllUnordered(
      statuses.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

/// 저장된 일정을 기기 알림 예약에 맞춘다(docs/mockups/schedule.md 3-3절).
///
/// 예약·변경·취소는 [scheduleProvider]의 상태가 바뀐 뒤, 곧 일정 저장이 성공한 직후에만
/// 한다. 저장이 실패하면 상태가 바뀌지 않으므로 예약도 그대로다. 예약 결과는 저장하지 않고
/// 이 상태에만 두며, 앱을 켤 때와 다시 앞에 올 때([refresh]) 기기 예약과 다시 맞춘다.
/// 모든 일은 들어온 순서대로 하나씩 처리한다.
class ScheduleAlarmNotifier extends Notifier<ScheduleAlarmState> {
  late ScheduleNotificationService _service;
  late DateTime Function() _now;
  Future<void> _queue = Future.value();

  /// 일정 id → 마지막으로 반영한 [ScheduleAlarmPlan.signature].
  final Map<String, String> _applied = {};

  /// 취소하지 못한 알림 번호. 다음 전체 맞춤([refresh]) 때 다시 취소한다.
  final Set<int> _uncancelled = {};

  /// 마지막 전체 맞춤에서 기기 예약 목록을 읽지 못해 남은 예약 정리를 못 했는지.
  bool _cleanupUnknown = false;

  /// 기기 예약과 처음 맞췄는지. 처음에는 남아 있는 예약도 함께 정리한다.
  bool _synced = false;

  @override
  ScheduleAlarmState build() {
    _service = ref.read(scheduleNotificationServiceProvider);
    _now = ref.read(scheduleClockProvider);
    ref.listen(scheduleProvider, (_, next) {
      if (!next.isReady) return;
      final full = !_synced;
      _synced = true;
      _enqueue(() => _sync(next.items, full: full));
    }, fireImmediately: true);
    return const ScheduleAlarmState();
  }

  /// 알림을 고를 때 권한을 확인하고, 없으면 시스템 창으로 묻는다. 권한이 이미 있어도
  /// 저장된 일정의 미예약·실패·빠진 예약을 다시 맞춘다. 저장 전 작성 내용은 예약하지 않는다.
  Future<void> requestPermission() => _enqueue(() async {
    final permission = await _guard(_service.request);
    await _onPermission(permission);
  });

  /// 지금 권한에 맞는 설정 화면을 연다. 돌아오면 [refresh]가 다시 확인한다.
  Future<void> openSettings() async {
    final permission =
        state.permission ?? ScheduleAlarmPermission.notificationsDenied;
    await _guard(() => _service.openSettings(permission));
  }

  /// 앱이 다시 앞에 올 때: 권한을 다시 확인하고 빠진 예약을 채운다.
  Future<void> refresh() => _enqueue(() async {
    final schedule = ref.read(scheduleProvider);
    if (!schedule.isReady) return;
    await _sync(schedule.items, full: true);
  });

  /// 예약에 실패한 일정을 다시 예약하고, 취소하지 못한 알림을 다시 취소한다.
  Future<void> retry() => refresh();

  Future<void> _onPermission(ScheduleAlarmPermission? permission) async {
    if (!ref.mounted || permission == null) return;
    final schedule = ref.read(scheduleProvider);
    if (!schedule.isReady) {
      state = ScheduleAlarmState(
        permission: permission,
        statuses: state.statuses,
        cancelFailed: state.cancelFailed,
      );
      return;
    }
    await _sync(schedule.items, full: true, permission: permission);
  }

  /// [items]에 맞춰 예약한다. [full]이면 모든 일정을 기기 예약과 다시 맞추고(남은 예약과
  /// 취소하지 못한 예약 정리 포함), 아니면 알림 관련 값이나 결과가 바뀐 일정만 반영한다.
  /// 기기 한도([ScheduleNotificationService.scheduleLimit])가 있으면 가까운 알림부터
  /// 그만큼만 예약하고 나머지는 [ScheduleAlarmStatus.waiting]으로 둔다.
  Future<void> _sync(
    List<ScheduleItem> items, {
    required bool full,
    ScheduleAlarmPermission? permission,
  }) async {
    permission ??= await _guard(_service.check);
    if (!ref.mounted) return;
    final pending = full ? await _guard(_service.pendingIds) : null;
    if (!ref.mounted) return;
    // 전체 맞춤에서 기기 예약 목록을 읽지 못하면 남은 예약을 정리했는지 알 수 없다.
    // 취소 실패처럼 안내하고, 다시 시도나 다음 전체 맞춤에서 다시 읽는다.
    if (full) _cleanupUnknown = pending == null;
    final now = _now();
    final previous = state.statuses;
    final statuses = <String, ScheduleAlarmStatus>{};
    final ids = {for (final item in items) item.id};

    /// 이번에 기기에 예약이 있다고 확인했거나 새로 예약한 번호.
    final placed = <int>{};

    /// 이번에 이미 취소한 번호. 마지막 정리에서 다시 부르지 않는다.
    final cancelled = <int>{};

    for (final id in _applied.keys.toList()) {
      if (ids.contains(id)) continue;
      _applied.remove(id);
      final notificationId = ScheduleAlarmRequest.notificationIdFor(id);
      if (await _cancel(notificationId)) cancelled.add(notificationId);
    }

    final plans = [
      for (final item in items)
        (
          item: item,
          request: ScheduleAlarmPlan.requestFor(item),
          signature: ScheduleAlarmPlan.signature(item),
        ),
    ];
    final waiting = _overLimit(plans, now, permission);
    final toSchedule = <({ScheduleItem item, ScheduleAlarmRequest request})>[];

    // 취소(강등·해제)를 먼저 모두 하고 예약은 나중에 해, 기기 한도를 잠시라도 넘지 않는다.
    for (final (:item, :request, :signature) in plans) {
      final status = waiting.contains(item.id)
          ? ScheduleAlarmStatus.waiting
          : _statusFor(request, now, permission);
      final scheduled = status == ScheduleAlarmStatus.scheduled;
      // 알림 값과 결과가 그대로이고 기기 예약도 남아 있으면 다시 예약하지 않는다.
      final same =
          _applied[item.id] == signature && previous[item.id] == status;
      if (same &&
          (!scheduled || pending == null || pending.contains(request!.id))) {
        statuses[item.id] = status;
        if (scheduled) placed.add(request!.id);
        continue;
      }
      _applied[item.id] = signature;
      if (scheduled) {
        toSchedule.add((item: item, request: request!));
        continue;
      }
      final notificationId = ScheduleAlarmRequest.notificationIdFor(item.id);
      if (await _cancel(notificationId)) cancelled.add(notificationId);
      statuses[item.id] = status;
      if (!ref.mounted) return;
    }

    for (final (:item, :request) in toSchedule) {
      final status = await _schedule(item, request);
      statuses[item.id] = status;
      if (status == ScheduleAlarmStatus.scheduled) placed.add(request.id);
      if (!ref.mounted) return;
    }

    // 새 예약이 같은 번호의 옛 예약을 덮었으므로, 예약에 성공한 번호만 취소 실패에서 뺀다.
    _uncancelled.removeAll(placed);
    // 처음 맞출 때와 다시 앞에 올 때, 지금 일정에 없는 남은 예약과 전에 취소하지 못한
    // 예약을 지운다.
    if (full) {
      final stale = {
        ...?pending,
        ..._uncancelled,
      }.difference(placed).difference(cancelled);
      for (final id in stale) {
        await _cancel(id);
      }
    }
    if (!ref.mounted) return;
    final next = ScheduleAlarmState(
      permission: permission,
      statuses: statuses,
      cancelFailed: _uncancelled.isNotEmpty || _cleanupUnknown,
    );
    // 다시 앞에 올 때마다 같은 결과로 화면을 다시 그리지 않게 한다.
    if (next != state) state = next;
  }

  /// 예약할 수 있는 알림이 기기 한도를 넘으면, 알림 시각이 먼 것부터 대기로 둘 일정 id.
  Set<String> _overLimit(
    List<({ScheduleItem item, ScheduleAlarmRequest? request, String signature})>
    plans,
    DateTime now,
    ScheduleAlarmPermission? permission,
  ) {
    final limit = _service.scheduleLimit;
    if (limit == null) return const {};
    final schedulable =
        [
          for (final plan in plans)
            if (_statusFor(plan.request, now, permission) ==
                ScheduleAlarmStatus.scheduled)
              plan,
        ]..sort((a, b) {
          final byTime = a.request!.at.compareTo(b.request!.at);
          return byTime != 0 ? byTime : a.item.id.compareTo(b.item.id);
        });
    return {for (final plan in schedulable.skip(limit)) plan.item.id};
  }

  ScheduleAlarmStatus _statusFor(
    ScheduleAlarmRequest? request,
    DateTime now,
    ScheduleAlarmPermission? permission,
  ) {
    if (request == null) return ScheduleAlarmStatus.off;
    if (!request.at.isAfter(now)) return ScheduleAlarmStatus.passed;
    if (permission == null) return ScheduleAlarmStatus.failed;
    if (permission != ScheduleAlarmPermission.granted) {
      return ScheduleAlarmStatus.denied;
    }
    return ScheduleAlarmStatus.scheduled;
  }

  /// [request]를 예약한다. 실패하면 다음 확인 때 다시 예약하도록 반영 기록을 지운다.
  Future<ScheduleAlarmStatus> _schedule(
    ScheduleItem item,
    ScheduleAlarmRequest request,
  ) async {
    try {
      await _service.schedule(request);
      return ScheduleAlarmStatus.scheduled;
    } catch (_) {
      _applied.remove(item.id);
      return ScheduleAlarmStatus.failed;
    }
  }

  /// 기기 예약을 취소한다. 실패하면 기억해 두고 안내한 뒤 다음 전체 맞춤 때 다시 한다.
  /// 성공하면 true.
  Future<bool> _cancel(int id) async {
    try {
      await _service.cancel(id);
      _uncancelled.remove(id);
      return true;
    } catch (_) {
      _uncancelled.add(id);
      return false;
    }
  }

  /// 기기 알림 호출의 실패는 일정 저장과 화면을 막지 않는다. 실패하면 null.
  Future<T?> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } catch (_) {
      return null;
    }
  }

  /// [task]를 차례대로 실행한다. 부르는 쪽(앱 재개, 알림 선택)은 결과를 기다리지
  /// 않으므로, 예상하지 못한 예외도 여기서 삼켜 처리되지 않은 오류가 되지 않게 한다.
  Future<void> _enqueue(Future<void> Function() task) {
    return _queue = _queue.then((_) => ref.mounted ? task() : null).catchError((
      Object e,
      StackTrace s,
    ) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: e, stack: s, library: 'schedule alarm'),
      );
    });
  }
}

final scheduleAlarmProvider =
    NotifierProvider<ScheduleAlarmNotifier, ScheduleAlarmState>(
      ScheduleAlarmNotifier.new,
    );
