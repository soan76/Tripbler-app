import 'package:flutter/material.dart';

import '../../models/schedule/schedule_item.dart';
import '../../providers/schedule/schedule_alarm_provider.dart';
import 'schedule_sheet_parts.dart';

/// 알림 칸 아래에 보이는 예약 문제(docs/mockups/schedule.md 3-3절).
enum ScheduleAlarmNotice {
  /// 권한이 없다. 누르면 설정을 연다.
  permission,

  /// 저장한 일정의 예약이 실패했다. 누르면 다시 예약한다.
  failed,
}

/// 알림 칸과 그 아래 안내(지난 알림 시각, 권한 필요, 예약 실패).
class ScheduleAlarmField extends StatelessWidget {
  const ScheduleAlarmField({
    super.key,
    required this.alarm,
    required this.mode,
    required this.onModeChanged,
    required this.isPassed,
    required this.onPressed,
    this.notice,
    this.onNoticeAction,
  });

  static const String passedMessage = '알림 시각이 지나 알림을 보낼 수 없어요';
  static const String permissionMessage = '알림을 보내려면 권한이 필요해요';
  static const String failedMessage = '알림 예약에 실패했어요';
  static const String openSettingsLabel = '설정 열기';
  static const String retryLabel = '다시 시도';
  static const String cancelFailedMessage = '취소한 알림이 그대로 울릴 수 있어요';

  /// 타임라인 제목 아래 작은 줄. 문제가 없으면 null. [warning]이면 알림이 가지 않는
  /// 문제(권한·실패)이고, 아니면 곧 예약될 대기 안내다.
  static ({String text, bool warning})? timelineNote(
    ScheduleAlarmStatus? status,
  ) => switch (status) {
    ScheduleAlarmStatus.denied => (text: '알림 미예약 · 권한 필요', warning: true),
    ScheduleAlarmStatus.failed => (text: failedMessage, warning: true),
    ScheduleAlarmStatus.waiting => (
      text: '알림 예약 대기 · 가까운 알림부터 예약해요',
      warning: false,
    ),
    _ => null,
  };

  final ScheduleAlarm alarm;
  final ScheduleAlarmMode mode;
  final ValueChanged<ScheduleAlarmMode>? onModeChanged;
  final bool isPassed;
  final VoidCallback? onPressed;

  /// 지나지 않은 알림에서만 보인다.
  final ScheduleAlarmNotice? notice;
  final VoidCallback? onNoticeAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // 지난 알림이면 예약 문제 안내보다 "보낼 수 없어요"를 먼저 보인다.
    final notice = isPassed || alarm == ScheduleAlarm.none ? null : this.notice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScheduleFlatButton(
          label: alarm.summary,
          semanticsLabel: '알림, ${alarm.summary}',
          onPressed: onPressed,
        ),
        if (alarm != ScheduleAlarm.none) ...[
          const SizedBox(height: 8),
          Text('알림 방식', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in ScheduleAlarmMode.values)
                ChoiceChip(
                  label: Text(option.label),
                  selected: option == mode,
                  showCheckmark: true,
                  onSelected: onModeChanged == null
                      ? null
                      : (_) => onModeChanged!(option),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                ),
            ],
          ),
        ],
        if (isPassed)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              passedMessage,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.tertiary,
              ),
            ),
          ),
        if (notice != null)
          _AlarmNotice(
            message: notice == ScheduleAlarmNotice.permission
                ? permissionMessage
                : failedMessage,
            actionLabel: notice == ScheduleAlarmNotice.permission
                ? openSettingsLabel
                : retryLabel,
            onAction: onNoticeAction,
          ),
      ],
    );
  }
}

/// 알림이 가지 않는 이유와 고치는 버튼을 한 줄에 둔다(docs/mockups/schedule.md 3-3절).
///
/// 빨간 아이콘 하나로 "알림이 안 간다"를 알리고, 문구는 본문 색으로 두어 경고처럼 보이지
/// 않게 한다. 폭이 모자라거나 글자가 커지면 버튼이 다음 줄 왼쪽으로 내려간다.
class _AlarmNotice extends StatelessWidget {
  const _AlarmNotice({
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final String message;
  final String actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          // 안내가 새로 나타나면 낭독기가 바로 읽는다.
          Semantics(
            liveRegion: true,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.notifications_off_outlined,
                  size: 18,
                  color: colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(message, style: theme.textTheme.bodyMedium),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              textStyle: theme.textTheme.labelLarge,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}

/// 지운 일정·해제한 알림의 기기 예약을 취소하지 못했을 때 일정 화면 위에 두는 안내.
/// "다시 시도"로 다시 취소한다.
///
/// 같은 자리의 백업 알림(_UnreadNotice)과 같은 폭·높이·여백의 띠로 두어 타임라인과
/// 구분하고, 색은 오류 색으로 달리해 "정보"가 아니라 "고쳐야 할 문제"임을 보인다.
/// 문제가 남아 있는 동안은 닫지 못하게 닫기 버튼을 두지 않는다.
class ScheduleAlarmCancelNotice extends StatelessWidget {
  const ScheduleAlarmCancelNotice({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Semantics(
      container: true,
      child: Material(
        color: colorScheme.errorContainer,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: Row(
              children: [
                Icon(
                  Icons.notifications_off_outlined,
                  color: colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  // 나타날 때 낭독기가 이 문장을 바로 읽는다.
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      ScheduleAlarmField.cancelFailedMessage,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                    foregroundColor: colorScheme.onErrorContainer,
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: theme.textTheme.labelLarge,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  child: const Text(ScheduleAlarmField.retryLabel),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
