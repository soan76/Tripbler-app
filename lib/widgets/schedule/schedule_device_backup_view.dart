import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/schedule/schedule_data.dart';
import '../../providers/schedule/schedule_backup_provider.dart';
import '../../screens/schedule_backup_detail_screen.dart';
import '../../utils/schedule/schedule_labels.dart';
import 'schedule_backup_parts.dart';
import 'schedule_impact_dialog.dart';

/// 휴지통 탭 아래의 "예전 백업" 묶음(설계 5-3, 목업 schedule-backup.html).
///
/// 기기 백업 저장소의 항목(읽지 못해 보관한 원래 내용, 이번 변경 전 직접 백업)을 보인다. 30일 규칙을
/// 적용하지 않고 사용자가 지워야 사라진다. 새 백업은 만들지 않으며(`지금 백업` 없음), 항목이 없거나
/// 아직 읽는 중이면 묶음을 숨긴다. 줄을 누르면 고른 일정만 되살리는 화면으로 간다.
class ScheduleLegacyBackupGroup extends ConsumerWidget {
  const ScheduleLegacyBackupGroup({super.key});

  static const String title = '예전 백업';
  static const String lead =
      '읽지 못해 보관한 원래 내용과 이전 버전에서 만든 백업이에요. '
      '30일이 지나도 지우지 않아요. 필요 없으면 직접 지워 주세요.';

  static void _show(BuildContext context, String message) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));

  /// 백업 한 줄의 내용 안내.
  static String summary(ScheduleBackupEntry entry) {
    return switch (entry.read.status) {
      ScheduleReadStatus.newerVersion => '새 버전 앱에서 만든 형식이라 이 버전에서는 읽을 수 없어요',
      ScheduleReadStatus.corrupt => '내용이 손상돼 읽을 수 없어요',
      ScheduleReadStatus.ok =>
        '되살릴 수 있는 일정 ${entry.items.length}개'
            '${entry.read.unreadable > 0 ? ' · 읽지 못한 항목 ${entry.read.unreadable}개' : ''}',
    };
  }

  /// 지울 백업의 영향 안내(목업 deleteLines).
  static List<ScheduleImpactLine> deleteImpact(
    ScheduleBackupNotifier notifier,
    List<ScheduleBackupEntry> entries,
  ) {
    final lost = notifier.lostIfDeleted({for (final e in entries) e.id});
    return [
      const ScheduleImpactLine('지금 일정과 휴지통은 바뀌지 않아요.'),
      if (entries.every((e) => !e.isReadable))
        const ScheduleImpactLine('읽을 수 있는 일정이 없는 백업이라 되살릴 내용은 없어요.')
      else
        lostImpact(lost.length, lost.map((i) => i.title)),
      if (entries.any((e) => e.isAuto))
        const ScheduleImpactLine('읽지 못해 보관한 원래 내용도 함께 사라져요.', warning: true),
      const ScheduleImpactLine('삭제한 백업은 되돌릴 수 없어요.'),
    ];
  }

  /// 지우면 잃는 일정 안내 한 줄.
  static ScheduleImpactLine lostImpact(int count, Iterable<String> titles) {
    if (count == 0) {
      return const ScheduleImpactLine(
        '여기 있는 일정은 모두 지금 일정·휴지통·다른 백업에 남아 있어 잃는 일정은 없어요.',
      );
    }
    return ScheduleImpactLine(
      '이 백업에만 있는 일정 $count개(${titles.take(2).join(', ')}'
      '${count > 2 ? ' 등' : ''})는 다시 되살릴 수 없게 돼요.',
      warning: true,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backups = ref.watch(scheduleBackupProvider);
    final notifier = ref.read(scheduleBackupProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final entries = backups.entries;
    final failed = backups.status == ScheduleBackupLoadStatus.failed;
    if (!failed && entries.isEmpty) return const SizedBox.shrink();

    Future<void> delete(ScheduleBackupEntry target) async {
      final ok = await confirmScheduleImpact(
        context,
        title:
            '$title · ${ScheduleLabels.dateTime(target.backup.savedAt)}을(를) 삭제할까요?',
        lines: deleteImpact(notifier, [target]),
        confirmLabel: '삭제',
      );
      if (!ok || !context.mounted) return;
      try {
        await notifier.delete({target.id});
        if (context.mounted) _show(context, '예전 백업을 삭제했어요');
      } catch (_) {
        if (context.mounted) _show(context, '삭제하지 못했어요. 다시 시도해 주세요');
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 목업 sect: 휴지통 목록과 성격이 다른 묶음이라 굵은 띠로 나누고 제목을 둔다.
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Divider(
            height: 8,
            thickness: 8,
            color: colorScheme.surfaceContainerHigh,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.titleSmall),
          ),
        ),
        const ScheduleBackupLead(lead),
        if (failed)
          ScheduleBackupMessage(
            title: '예전 백업을 읽지 못했어요',
            icon: Icons.error_outline,
            error: true,
            actionLabel: '다시 시도',
            onAction: notifier.reload,
          )
        else ...[
          Divider(height: 1, color: colorScheme.outlineVariant),
          for (final entry in entries) ...[
            ScheduleBackupRow(
              stamp: ScheduleLabels.dateTime(entry.backup.savedAt),
              tag: entry.isAuto ? '읽지 못해 보관' : '직접 백업',
              tagWarning: entry.isAuto,
              summary: summary(entry),
              summaryWarning: !entry.isReadable || entry.read.unreadable > 0,
              onOpen: () => ScheduleBackupDetailScreen.open(context, entry.id),
              onDelete: () => delete(entry),
            ),
            Divider(height: 1, color: colorScheme.outlineVariant),
          ],
        ],
      ],
    );
  }
}
