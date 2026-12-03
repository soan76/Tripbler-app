import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/schedule/schedule_item.dart';
import '../../providers/schedule/schedule_alarm_provider.dart';
import '../../providers/schedule/schedule_draft_provider.dart';
import '../../providers/schedule/schedule_provider.dart';
import 'schedule_alarm_field.dart';
import 'schedule_pickers.dart';

/// 입력 카드·수정 화면의 알림 줄(docs/mockups/schedule.md 2-3·3-3절).
///
/// 알림을 고를 때 권한을 확인하고 없으면 묻는다. 기기 예약은 저장이 성공한 뒤
/// [scheduleAlarmProvider]가 한다. 권한이 없으면 "설정 열기", 저장한 일정의 예약이
/// 실패했으면 "다시 시도"를 보인다.
class ScheduleEditorAlarm extends ConsumerWidget {
  const ScheduleEditorAlarm({
    super.key,
    required this.enabled,
    required this.beforePick,
  });

  final bool enabled;

  /// 선택 창을 열기 전에 부른다(굴리던 시간 휠 값을 먼저 반영한다).
  final VoidCallback beforePick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(scheduleDraftProvider);
    if (draft == null) return const SizedBox.shrink();
    final alarms = ref.watch(scheduleAlarmProvider);
    final notice = _notice(draft, alarms);
    return ScheduleAlarmField(
      alarm: draft.alarm,
      mode: draft.alarmMode,
      onModeChanged: enabled
          ? ref.read(scheduleDraftProvider.notifier).setAlarmMode
          : null,
      isPassed: draft.isAlarmPassed(ref.read(scheduleClockProvider)()),
      onPressed: enabled ? () => _pick(context, ref, draft.alarm) : null,
      notice: notice,
      onNoticeAction: notice == null ? null : () => _onNotice(ref, notice),
    );
  }

  Future<void> _pick(
    BuildContext context,
    WidgetRef ref,
    ScheduleAlarm selected,
  ) async {
    beforePick();
    final alarm = await SchedulePickers.pickAlarm(context, selected: selected);
    if (alarm == null || !context.mounted) return;
    ref.read(scheduleDraftProvider.notifier).setAlarm(alarm);
    final draft = ref.read(scheduleDraftProvider);
    final passed = draft?.isAlarmPassed(ref.read(scheduleClockProvider)());
    if (alarm != ScheduleAlarm.none && passed == false) {
      ref.read(scheduleAlarmProvider.notifier).requestPermission();
    }
  }

  static ScheduleAlarmNotice? _notice(
    ScheduleDraft draft,
    ScheduleAlarmState alarms,
  ) {
    if (draft.alarm == ScheduleAlarm.none) return null;
    if (alarms.needsPermission) return ScheduleAlarmNotice.permission;
    final editing = draft.editing;
    if (editing != null &&
        alarms.statusOf(editing.id) == ScheduleAlarmStatus.failed) {
      return ScheduleAlarmNotice.failed;
    }
    return null;
  }

  static void _onNotice(WidgetRef ref, ScheduleAlarmNotice notice) {
    final alarms = ref.read(scheduleAlarmProvider.notifier);
    if (notice == ScheduleAlarmNotice.permission) {
      alarms.openSettings();
    } else {
      alarms.retry();
    }
  }
}
