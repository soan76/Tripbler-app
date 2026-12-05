import 'package:flutter/material.dart';

/// 보관함의 휴지통·예전 백업·서버 저장 목록이 함께 쓰는 화면 조각(설계 5-3, 목업 schedule-backup.html).

final _buttonShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(4),
);

/// 위치 설명 문단.
class ScheduleBackupLead extends StatelessWidget {
  const ScheduleBackupLead(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 목록 위의 안내(불러오기 실패, 가득 참 등). 오류는 색만이 아니라 아이콘과 바탕으로도 구분한다.
///
/// 오류는 설명 문단과 섞이지 않게 오류 바탕의 띠로, 그 밖에는 아이콘을 둔 흐린 글자로 보인다.
class ScheduleBackupNotice extends StatelessWidget {
  const ScheduleBackupNotice(this.text, {super.key, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final color = error
        ? colorScheme.onErrorContainer
        : colorScheme.onSurfaceVariant;
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          error ? Icons.error_outline : Icons.info_outline,
          size: 20,
          color: error ? colorScheme.error : color,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(color: color),
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: error
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
                child: content,
              ),
            )
          : Padding(padding: const EdgeInsets.only(left: 4), child: content),
    );
  }
}

/// 목록 자리의 가운데 안내(빈 목록, 실패 + 다시 시도, 로그인 등).
///
/// 실패는 [error]로 표시해 빈 목록과 한눈에 구분한다(오류색 아이콘 + 제목).
class ScheduleBackupMessage extends StatelessWidget {
  const ScheduleBackupMessage({
    super.key,
    required this.title,
    this.detail,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.icon,
    this.error = false,
  });

  final String title;
  final String? detail;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;

  /// 상태를 알리는 아이콘(제목 위). 없으면 글자만 보인다.
  final IconData? icon;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final label = actionLabel;
    final stateIcon = icon;
    return Padding(
      // 좁은 화면(폭 320)에서도 두 줄 안내가 한 줄씩 들어가게 옆 여백은 24.
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        children: [
          if (stateIcon != null) ...[
            Icon(
              stateIcon,
              size: 32,
              color: error ? colorScheme.error : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
          ],
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              color: error ? colorScheme.error : null,
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 4),
            Text(
              detail!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (label != null) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onAction,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: _buttonShape,
              ),
              icon: Icon(actionIcon ?? Icons.refresh),
              label: Text(label),
            ),
          ],
        ],
      ),
    );
  }
}

/// 백업 한 줄(누르면 되살리기 화면)과 `삭제`. [retryable]이면 `다시 받기`도 둔다.
///
/// 기본 모양(예전 백업): 위에 시각과 [tag] 꼬리표, 아래에 요약.
/// [ScheduleBackupRow.record](서버 기록): 위에 기록 이름, 아래에 "시각 · 요약"(목업 serverTab).
class ScheduleBackupRow extends StatelessWidget {
  const ScheduleBackupRow({
    super.key,
    required this.stamp,
    required this.tag,
    required this.summary,
    required this.onOpen,
    required this.onDelete,
    this.onLongPress,
    this.tagWarning = false,
    this.summaryWarning = false,
    this.retryable = false,
    this.onRetry,
  }) : _record = false;

  /// 서버 기록 줄: 이름([label])이 제목, 그 아래 만든 시각과 요약.
  const ScheduleBackupRow.record({
    super.key,
    required String label,
    required this.stamp,
    required this.summary,
    required this.onOpen,
    required this.onDelete,
    this.onLongPress,
    this.summaryWarning = false,
  }) : tag = label,
       tagWarning = false,
       retryable = false,
       onRetry = null,
       _record = true;

  final String stamp;

  /// 기본 모양에서는 시각 옆 꼬리표, [ScheduleBackupRow.record]에서는 기록 이름.
  final String tag;
  final String summary;
  final bool tagWarning;
  final bool summaryWarning;
  final VoidCallback? onOpen;
  final VoidCallback? onDelete;

  /// 길게 누르기(서버 저장의 선택 모드 시작). null이면 하지 않는다.
  final VoidCallback? onLongPress;

  /// 내용을 받지 못한 서버 백업 줄. [onRetry]가 null이면 버튼을 끈다.
  final bool retryable;
  final VoidCallback? onRetry;

  final bool _record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final muted = colorScheme.onSurfaceVariant;
    final summaryStyle = theme.textTheme.bodySmall?.copyWith(
      color: summaryWarning ? colorScheme.error : muted,
    );
    final List<Widget> lines = _record
        ? [
            Text(tag, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            // 시각은 흐린 색, 요약은 문제가 있을 때만 오류색.
            Text.rich(
              TextSpan(
                text: '$stamp · ',
                children: [TextSpan(text: summary, style: summaryStyle)],
              ),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ]
        : [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(stamp, style: theme.textTheme.titleMedium),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: tagWarning
                        ? colorScheme.errorContainer
                        : colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    child: Text(
                      tag,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: tagWarning
                            ? colorScheme.onErrorContainer
                            : muted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(summary, style: summaryStyle),
          ];
    final name = _record ? tag : '$stamp 백업';
    return Row(
      children: [
        Expanded(
          // 낭독기는 줄 내용을 한 버튼으로 읽는다(삭제 버튼은 따로).
          child: MergeSemantics(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: onOpen,
                onLongPress: onLongPress,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 72),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: lines,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (retryable)
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: Text('다시 받기', semanticsLabel: '$name 다시 받기'),
          ),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: TextButton(
            onPressed: onDelete,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: colorScheme.error,
            ),
            child: Text('삭제', semanticsLabel: '$name 삭제'),
          ),
        ),
      ],
    );
  }
}
