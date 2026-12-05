import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/schedule/schedule_data.dart';
import '../../providers/schedule/schedule_provider.dart';
import '../../utils/schedule/schedule_labels.dart';
import 'schedule_backup_parts.dart';
import 'schedule_device_backup_view.dart';
import 'schedule_impact_dialog.dart';

/// 보관함의 휴지통 탭(설계 5-3, docs/mockups/schedule.md 4-2, 목업 schedule-backup.html).
///
/// 지운 일정을 최근 지운 것부터 보이고, 줄마다 `되살리기`·`삭제`(영구), 위에 `비우기`를 둔다.
/// 일정을 불러오지 못한 상태면 모두 막는다. 아래에 "예전 백업" 묶음을 둔다.
class ScheduleTrashView extends ConsumerStatefulWidget {
  const ScheduleTrashView({super.key});

  static const String lead = '지운 일정은 30일 동안 여기 있어요. 지나면 자동으로 사라져요.';
  static const String emptyText = '휴지통이 비어 있어요.';
  static const String loadFailedText =
      '일정을 불러오지 못해 지금은 되살리거나 지울 수 없어요. 일정 화면에서 다시 시도해 주세요.';

  /// [now] 기준으로 사라지기까지 남은 날. 일 단위로 올림하고 적어도 1일이다
  /// (29일 23시간 → 30일, 1시간 → 1일).
  static int daysLeft(TrashedScheduleItem trashed, DateTime now) {
    final left = trashed.trashedAt
        .add(TrashedScheduleItem.retention)
        .difference(now);
    return math.max(
      1,
      (left.inMicroseconds / Duration.microsecondsPerDay).ceil(),
    );
  }

  /// 최근 지운 것부터. 같은 시각이면 나중에 들어간 것이 앞이다.
  static List<TrashedScheduleItem> newestFirst(
    List<TrashedScheduleItem> trashed,
  ) {
    final indexed = trashed.indexed.toList()
      ..sort((a, b) {
        final byTime = b.$2.trashedAt.compareTo(a.$2.trashedAt);
        return byTime != 0 ? byTime : b.$1.compareTo(a.$1);
      });
    return [for (final (_, t) in indexed) t];
  }

  @override
  ConsumerState<ScheduleTrashView> createState() => _ScheduleTrashViewState();
}

class _ScheduleTrashViewState extends ConsumerState<ScheduleTrashView> {
  /// 되살리기·삭제·비우기 중(두 번 눌러 겹치지 않게).
  bool _busy = false;

  ScheduleNotifier get _notifier => ref.read(scheduleProvider.notifier);

  void _show(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _run(
    Future<void> Function() action, {
    required String done,
    required String failed,
  }) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) _show(done);
    } catch (_) {
      if (mounted) _show(failed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore(TrashedScheduleItem trashed) => _run(
    () => _notifier.restoreFromTrash({trashed.item.id}),
    done: '"${trashed.item.title}"을(를) 타임라인으로 되살렸어요',
    failed: '되살리지 못했어요. 다시 시도해 주세요',
  );

  Future<void> _delete(TrashedScheduleItem trashed) async {
    final ok = await confirmScheduleImpact(
      context,
      title: '"${trashed.item.title}"을(를) 영구 삭제할까요?',
      lines: const [ScheduleImpactLine('휴지통에서 지우면 되돌릴 수 없어요.')],
      confirmLabel: '영구 삭제',
    );
    if (!ok || !mounted) return;
    await _run(
      () => _notifier.deleteFromTrash({trashed.item.id}),
      done: '영구 삭제했어요',
      failed: '삭제하지 못했어요. 다시 시도해 주세요',
    );
  }

  Future<void> _empty(int count) async {
    final ok = await confirmScheduleImpact(
      context,
      title: '휴지통의 일정 $count개를 모두 지울까요?',
      lines: const [
        ScheduleImpactLine('되돌릴 수 없어요.'),
        ScheduleImpactLine('예전 백업은 그대로예요.'),
      ],
      confirmLabel: '비우기',
    );
    if (!ok || !mounted) return;
    await _run(
      _notifier.emptyTrash,
      done: '휴지통을 비웠어요',
      failed: '휴지통을 비우지 못했어요. 다시 시도해 주세요',
    );
  }

  @override
  Widget build(BuildContext context) {
    final schedule = ref.watch(scheduleProvider);
    final now = ref.watch(scheduleClockProvider)();
    final colorScheme = Theme.of(context).colorScheme;
    final ready = schedule.isReady;
    final enabled = ready && !_busy;
    final trashed = ScheduleTrashView.newestFirst(schedule.trashed);

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const ScheduleBackupLead(ScheduleTrashView.lead),
        // 목업 acts-row: 폭 전체의 외곽선 버튼. 되돌릴 수 없는 동작이라 채우지 않고 오류색 테두리만.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: OutlinedButton(
            key: const ValueKey('schedule-trash-empty'),
            onPressed: enabled && trashed.isNotEmpty
                ? () => _empty(trashed.length)
                : null,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: colorScheme.error,
              side: BorderSide(
                color: enabled && trashed.isNotEmpty
                    ? colorScheme.error
                    : colorScheme.onSurface.withValues(alpha: 0.12),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            child: const Text('비우기'),
          ),
        ),
        if (schedule.status == ScheduleLoadStatus.failed)
          const ScheduleBackupNotice(
            ScheduleTrashView.loadFailedText,
            error: true,
          )
        else if (schedule.status == ScheduleLoadStatus.loading)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (trashed.isEmpty)
          const ScheduleBackupMessage(title: ScheduleTrashView.emptyText)
        else ...[
          Divider(height: 1, color: colorScheme.outlineVariant),
          for (final t in trashed) ...[
            _TrashRow(
              trashed: t,
              daysLeft: ScheduleTrashView.daysLeft(t, now),
              onRestore: enabled ? () => _restore(t) : null,
              onDelete: enabled ? () => _delete(t) : null,
            ),
            Divider(height: 1, color: colorScheme.outlineVariant),
          ],
        ],
        const ScheduleLegacyBackupGroup(),
      ],
    );
  }
}

/// 휴지통 한 줄: 일정 시각·제목·"N일 남음 · M월 d일에 지움"과 `되살리기`·`삭제`.
///
/// 남은 날만 강조하고(사흘 안이면 오류색), 되살리기는 기본색·삭제는 오류색으로 구분한다.
/// 글자를 크게 키운 화면에서는 제목이 눌리지 않게 버튼을 제목 아래로 내린다.
class _TrashRow extends StatelessWidget {
  const _TrashRow({
    required this.trashed,
    required this.daysLeft,
    required this.onRestore,
    required this.onDelete,
  });

  final TrashedScheduleItem trashed;
  final int daysLeft;
  final VoidCallback? onRestore;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final muted = colorScheme.onSurfaceVariant;
    final item = trashed.item;
    final at = trashed.trashedAt;
    // 사흘 안에 사라지면 오류색으로 알린다.
    final soon = daysLeft <= 3;
    final text = MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ScheduleLabels.dateTime(item.startsAt),
            style: theme.textTheme.labelMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 4),
          Text(item.title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$daysLeft일 남음',
                  style: soon
                      ? theme.textTheme.labelMedium?.copyWith(
                          color: colorScheme.error,
                        )
                      : null,
                ),
                TextSpan(text: ' · ${at.month}월 ${at.day}일에 지움'),
              ],
            ),
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          key: ValueKey('schedule-trash-restore-${item.id}'),
          onPressed: onRestore,
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          child: Text('되살리기', semanticsLabel: '${item.title} 되살리기'),
        ),
        const SizedBox(width: 4),
        TextButton(
          key: ValueKey('schedule-trash-delete-${item.id}'),
          onPressed: onDelete,
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            foregroundColor: colorScheme.error,
          ),
          child: Text('삭제', semanticsLabel: '${item.title} 영구 삭제'),
        ),
      ],
    );
    // 본문 글자(16)가 20을 넘게 커지면 버튼을 아래 줄로 내린다.
    final large = MediaQuery.textScalerOf(context).scale(16) > 20;
    if (large) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsets.only(right: 12), child: text),
            const SizedBox(height: 4),
            Align(alignment: Alignment.centerRight, child: actions),
          ],
        ),
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 72),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
              child: text,
            ),
          ),
          Padding(padding: const EdgeInsets.only(right: 8), child: actions),
        ],
      ),
    );
  }
}
