import 'package:flutter/material.dart';

import '../../models/schedule/schedule_item.dart';
import 'schedule_sheet_parts.dart';

/// 알림 칸과 그 아래 안내(알림 방식, 지난 알림 시각, 알림 예약 준비 중).
class ScheduleAlarmField extends StatelessWidget {
  const ScheduleAlarmField({
    super.key,
    required this.alarm,
    required this.mode,
    required this.onModeChanged,
    required this.isPassed,
    required this.onPressed,
  });

  static const String passedMessage = '알림 시각이 지나 알림을 보낼 수 없어요';

  /// 알림 예약은 아직 만들지 않아 고른 값만 저장한다는 안내.
  static const String notSentMessage = '알림 보내기는 준비 중이에요. 고른 값만 저장돼요.';

  final ScheduleAlarm alarm;
  final ScheduleAlarmMode mode;
  final ValueChanged<ScheduleAlarmMode>? onModeChanged;
  final bool isPassed;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final String? note;
    final Color noteColor;
    if (isPassed) {
      note = passedMessage;
      noteColor = colorScheme.tertiary;
    } else if (alarm != ScheduleAlarm.none) {
      note = notSentMessage;
      noteColor = colorScheme.onSurfaceVariant;
    } else {
      note = null;
      noteColor = colorScheme.onSurfaceVariant;
    }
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
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              note,
              style: theme.textTheme.bodySmall?.copyWith(color: noteColor),
            ),
          ),
      ],
    );
  }
}
