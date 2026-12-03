import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/schedule/schedule_data.dart';
import '../../providers/schedule/schedule_backup_provider.dart';
import '../../providers/schedule/schedule_provider.dart';
import '../../screens/schedule_backup_detail_screen.dart';
import '../../services/schedule/schedule_backup_store.dart';
import '../../utils/schedule/schedule_labels.dart';
import 'schedule_backup_parts.dart';
import 'schedule_impact_dialog.dart';

/// 기기 백업 목록(docs/mockups/schedule.md 4절, 목업 schedule-backup.html).
///
/// `지금 백업`으로 지금 일정의 복사본을 만들고(직접 백업 최근 3개), 줄을 누르면 고른 일정만
/// 되살린다. 줄마다 `삭제`, 위에 `전체 삭제`.
class ScheduleDeviceBackupView extends ConsumerWidget {
  const ScheduleDeviceBackupView({super.key});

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
      const ScheduleImpactLine('지금 일정과 보관함은 바뀌지 않아요.'),
      if (entries.every((e) => !e.isReadable))
        const ScheduleImpactLine('읽을 수 있는 일정이 없는 백업이라 되살릴 내용은 없어요.')
      else
        lostImpact(lost.length, lost.map((i) => i.title)),
      if (entries.any((e) => e.isAuto))
        const ScheduleImpactLine('읽지 못해 보관한 원래 내용도 함께 사라져요.', warning: true),
      const ScheduleImpactLine('삭제한 백업은 되돌릴 수 없어요.'),
    ];
  }

  /// 지우면 잃는 일정 안내 한 줄(기기·서버 공용).
  static ScheduleImpactLine lostImpact(int count, Iterable<String> titles) {
    if (count == 0) {
      return const ScheduleImpactLine(
        '여기 있는 일정은 모두 지금 일정·보관함·다른 백업에 남아 있어 잃는 일정은 없어요.',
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
    final schedule = ref.watch(scheduleProvider);
    final notifier = ref.read(scheduleBackupProvider.notifier);
    final colorScheme = Theme.of(context).colorScheme;
    final failed = schedule.status == ScheduleLoadStatus.failed;
    final hasItems = schedule.items.isNotEmpty || schedule.archived.isNotEmpty;
    final same = notifier.isSameAsLastManual(schedule);
    final ready = backups.status == ScheduleBackupLoadStatus.ready;
    final canBackup = ready && schedule.isReady && hasItems && !same;
    final entries = backups.entries;

    Future<void> backupNow() async {
      final out = notifier.rotatedOut;
      if (out != null) {
        final ok = await confirmScheduleImpact(
          context,
          title: '직접 백업이 이미 ${ScheduleBackupStore.maxManual}개예요',
          lines: [
            ScheduleImpactLine(
              '새로 만들면 가장 오래된 직접 백업(${ScheduleLabels.dateTime(out.backup.savedAt)}, '
              '${summary(out)})이 지워져요.',
            ),
            ...deleteImpact(notifier, [out]).skip(1).take(1),
            const ScheduleImpactLine('읽지 못해 보관한 백업과 지금 일정은 바뀌지 않아요.'),
          ],
          confirmLabel: '백업하고 지우기',
        );
        if (!ok || !context.mounted) return;
      }
      try {
        await notifier.backupNow();
        if (context.mounted) _show(context, '이 기기에 일정을 백업했어요');
      } catch (_) {
        if (context.mounted) _show(context, '백업하지 못했어요. 다시 시도해 주세요');
      }
    }

    Future<void> delete(List<ScheduleBackupEntry> targets) async {
      final ok = await confirmScheduleImpact(
        context,
        title: targets.length > 1
            ? '기기 백업 ${targets.length}개를 모두 삭제할까요?'
            : '기기 백업 · ${ScheduleLabels.dateTime(targets.single.backup.savedAt)}을(를) 삭제할까요?',
        lines: deleteImpact(notifier, targets),
        confirmLabel: targets.length > 1 ? '모두 삭제' : '삭제',
      );
      if (!ok || !context.mounted) return;
      try {
        await notifier.delete({for (final e in targets) e.id});
        if (context.mounted) _show(context, '백업을 삭제했어요');
      } catch (_) {
        if (context.mounted) _show(context, '삭제하지 못했어요. 다시 시도해 주세요');
      }
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        ScheduleBackupLead(
          '이 기기에만 저장돼요. 앱을 지우면 함께 사라져요. 직접 백업은 최근 '
          '${ScheduleBackupStore.maxManual}개까지 남아요. 읽지 못해 보관한 백업은 개수에 세지 않고, '
          '직접 지우기 전에는 지우지 않아요.',
        ),
        ScheduleBackupActions(
          backupKey: const ValueKey('schedule-backup-now'),
          deleteAllKey: const ValueKey('schedule-backup-delete-all'),
          onBackup: canBackup ? backupNow : null,
          onDeleteAll: entries.isEmpty ? null : () => delete(entries),
        ),
        if (failed)
          const ScheduleBackupNotice(
            '일정을 불러오지 못해 지금은 백업하거나 되살릴 수 없어요. 일정 화면에서 다시 시도해 주세요.',
            error: true,
          )
        else if (!hasItems)
          const ScheduleBackupNotice('백업할 일정이 없어요.')
        else if (same)
          const ScheduleBackupNotice('지금 일정이 마지막 직접 백업과 같아요.'),
        if (backups.status == ScheduleBackupLoadStatus.loading)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (backups.status == ScheduleBackupLoadStatus.failed)
          ScheduleBackupMessage(
            title: '백업 목록을 읽지 못했어요',
            icon: Icons.error_outline,
            error: true,
            actionLabel: '다시 시도',
            onAction: notifier.reload,
          )
        else if (entries.isEmpty)
          ScheduleBackupMessage(
            title: '기기 백업이 없어요.',
            // 백업할 수 있을 때만 다음 행동을 알린다(못 하면 위 안내가 이유를 말한다).
            detail: canBackup ? '지금 백업을 누르면 지금 일정의 복사본을 이 기기에 만들어요.' : null,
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
              onDelete: () => delete([entry]),
            ),
            Divider(height: 1, color: colorScheme.outlineVariant),
          ],
        ],
      ],
    );
  }
}
