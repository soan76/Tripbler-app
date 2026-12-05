import 'package:flutter/material.dart';

import 'schedule_impact_dialog.dart';

// 서버 저장 탭의 여러 개 지우기(선택 모드) 화면 조각(설계 5-3 "여러 개 지우기", 목업 pickView).
//
// 선택 상태는 서버 저장 목록이 들고, 여기에는 위 막대·고르는 줄·아래 삭제 버튼·확인창만 둔다.

/// 위 막대: `닫기(X) · N개 선택 · 전체 선택`(모두 골랐으면 `선택 해제`).
class ScheduleServerSelectionBar extends StatelessWidget {
  const ScheduleServerSelectionBar({
    super.key,
    required this.count,
    required this.allPicked,
    required this.onClose,
    required this.onToggleAll,
  });

  final int count;
  final bool allPicked;
  final VoidCallback onClose;
  final VoidCallback? onToggleAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('schedule-server-select-close'),
            tooltip: '선택 취소',
            onPressed: onClose,
            icon: const Icon(Icons.close),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text('$count개 선택', style: theme.textTheme.titleMedium),
            ),
          ),
          TextButton(
            key: const ValueKey('schedule-server-select-all'),
            onPressed: onToggleAll,
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: Text(allPicked ? '선택 해제' : '전체 선택'),
          ),
        ],
      ),
    );
  }
}

/// 고르는 줄: 선택 칸 · 기록 이름 · 만든 시각과 일정 수. 줄 어디를 눌러도 고르기가 바뀐다.
class ScheduleServerPickRow extends StatelessWidget {
  const ScheduleServerPickRow({
    super.key,
    required this.label,
    required this.detail,
    required this.picked,
    required this.onToggle,
  });

  final String label;
  final String detail;
  final bool picked;

  /// null이면 고르기를 바꿀 수 없다(삭제 중 등).
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: InkWell(
        onTap: onToggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 20, 8),
            child: Row(
              children: [
                Checkbox(
                  value: picked,
                  onChanged: onToggle == null ? null : (_) => onToggle!(),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: theme.textTheme.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        detail,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 아래 `삭제 (N)` 버튼(오류색, 0개거나 [onDelete]가 null이면 꺼짐).
class ScheduleServerSelectionFooter extends StatelessWidget {
  const ScheduleServerSelectionFooter({
    super.key,
    required this.count,
    required this.onDelete,
  });

  final int count;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: FilledButton(
          key: const ValueKey('schedule-server-select-delete'),
          onPressed: count > 0 ? onDelete : null,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          child: Text(count > 0 ? '삭제 ($count)' : '삭제'),
        ),
      ),
    );
  }
}

/// 고른 서버 기록 [labels](목록 순서)를 지울지 묻는다. [all]이면 모두 지운다고 알린다.
/// 이름은 3개까지 보이고 나머지는 "외 N개"로 줄인다.
Future<bool> confirmServerRecordsDelete(
  BuildContext context, {
  required List<String> labels,
  required bool all,
}) {
  final count = labels.length;
  final names = labels.take(3).map((l) => '"$l"').join(', ');
  return confirmScheduleImpact(
    context,
    title: all ? '서버 기록 $count개를 모두 삭제할까요?' : '서버 기록 $count개를 삭제할까요?',
    lines: [
      ScheduleImpactLine(count > 3 ? '$names 외 ${count - 3}개' : names),
      const ScheduleImpactLine('지금 일정과 휴지통은 바뀌지 않아요.'),
      const ScheduleImpactLine('지운 기록은 되돌릴 수 없어요.'),
    ],
    confirmLabel: '$count개 삭제',
  );
}
