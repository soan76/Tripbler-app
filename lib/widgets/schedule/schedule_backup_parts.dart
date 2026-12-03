import 'package:flutter/material.dart';

/// 기기·서버 백업 목록이 함께 쓰는 화면 조각(docs/mockups/schedule.md 4절, 목업 schedule-backup.html).

final _buttonShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(4),
);

// 폭 320·큰 글자에서도 두 버튼 이름이 들어가게 옆 여백을 줄인다.
const _buttonPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 8);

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

/// `지금 백업 | 전체 삭제` 두 버튼.
class ScheduleBackupActions extends StatelessWidget {
  const ScheduleBackupActions({
    super.key,
    required this.backupKey,
    required this.deleteAllKey,
    required this.onBackup,
    required this.onDeleteAll,
  });

  final Key backupKey;
  final Key deleteAllKey;
  final VoidCallback? onBackup;
  final VoidCallback? onDeleteAll;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: FilledButton(
              key: backupKey,
              onPressed: onBackup,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                padding: _buttonPadding,
                shape: _buttonShape,
              ),
              child: const Text('지금 백업', textAlign: TextAlign.center),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              key: deleteAllKey,
              onPressed: onDeleteAll,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                padding: _buttonPadding,
                foregroundColor: colorScheme.error,
                side: BorderSide(
                  color: onDeleteAll == null
                      ? colorScheme.onSurface.withValues(alpha: 0.12)
                      : colorScheme.error,
                ),
                shape: _buttonShape,
              ),
              child: const Text('전체 삭제', textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
    );
  }
}

/// 꺼진 `지금 백업`의 이유 같은 한 줄 안내. 오류는 색만이 아니라 아이콘으로도 구분한다.
class ScheduleBackupNotice extends StatelessWidget {
  const ScheduleBackupNotice(this.text, {super.key, this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final color = error ? colorScheme.error : colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            error ? Icons.error_outline : Icons.info_outline,
            size: 20,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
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

/// 백업 한 줄: 시각·표시·요약(누르면 되살리기 화면)과 `삭제`. [retryable]이면 `다시 받기`도 둔다.
class ScheduleBackupRow extends StatelessWidget {
  const ScheduleBackupRow({
    super.key,
    required this.stamp,
    required this.tag,
    required this.summary,
    required this.onOpen,
    required this.onDelete,
    this.tagWarning = false,
    this.summaryWarning = false,
    this.retryable = false,
    this.onRetry,
  });

  final String stamp;
  final String tag;
  final String summary;
  final bool tagWarning;
  final bool summaryWarning;
  final VoidCallback? onOpen;
  final VoidCallback? onDelete;

  /// 내용을 받지 못한 서버 백업 줄. [onRetry]가 null이면 버튼을 끈다.
  final bool retryable;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Row(
      children: [
        Expanded(
          // 낭독기는 시각·표시·요약을 한 버튼으로 읽는다(삭제 버튼은 따로).
          child: MergeSemantics(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: onOpen,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 72),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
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
                                        : colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          summary,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: summaryWarning
                                ? colorScheme.error
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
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
            child: Text('다시 받기', semanticsLabel: '$stamp 백업 다시 받기'),
          ),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: TextButton(
            onPressed: onDelete,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: colorScheme.error,
            ),
            child: Text('삭제', semanticsLabel: '$stamp 백업 삭제'),
          ),
        ),
      ],
    );
  }
}
