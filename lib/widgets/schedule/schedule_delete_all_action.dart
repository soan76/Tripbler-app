import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/schedule/schedule_delete_plan.dart';
import '../../providers/schedule/schedule_backup_provider.dart';
import '../../providers/schedule/schedule_provider.dart';
import '../../utils/schedule/schedule_labels.dart';

/// 일정 탭 상단 전체 삭제 버튼과 확인 흐름. 삭제·백업 판단은 Notifier가 맡는다.
class ScheduleDeleteAllAction extends ConsumerStatefulWidget {
  const ScheduleDeleteAllAction({super.key});

  @override
  ConsumerState<ScheduleDeleteAllAction> createState() =>
      _ScheduleDeleteAllActionState();
}

class _ScheduleDeleteAllActionState
    extends ConsumerState<ScheduleDeleteAllAction> {
  bool _busy = false;
  bool _confirming = false;

  Future<void> _delete() async {
    if (_busy) return;
    setState(() => _busy = true);
    final schedules = ref.read(scheduleProvider.notifier);
    final backups = ref.read(scheduleBackupProvider.notifier);
    String? message;
    try {
      final plan = await schedules.prepareDeleteAll();
      if (!mounted) return;
      setState(() => _confirming = true);
      final backup = await showDialog<bool>(
        context: context,
        builder: (_) => _DeleteAllDialog(plan: plan),
      );
      if (backup == null || !mounted) return;
      setState(() => _confirming = false);
      await schedules.deleteAll(plan, backup: backup);
      message = '일정 ${plan.items.length}개를 삭제했어요';
    } on ScheduleDeleteChanged {
      message = '일정이나 백업이 바뀌었어요. 다시 확인해 주세요';
    } catch (_) {
      message = '백업 확인 또는 저장에 실패해 삭제하지 못했어요. 다시 시도해 주세요';
    } finally {
      // 백업 성공 뒤 일정 저장만 실패해도 만들어진 백업은 목록에 반영한다.
      if (mounted) {
        await backups.reload();
        if (mounted) {
          setState(() {
            _busy = false;
            _confirming = false;
          });
          if (message != null) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(message)));
          }
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canDelete = ref.watch(
      scheduleProvider.select((s) => s.isReady && s.items.isNotEmpty),
    );
    return IconButton(
      key: const ValueKey('schedule-delete-all'),
      tooltip: _busy ? '일정 삭제 처리 중' : '일정 전체 삭제',
      onPressed: canDelete && !_busy ? _delete : null,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: _busy && !_confirming
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.delete_outline),
    );
  }
}

class _DeleteAllDialog extends StatefulWidget {
  const _DeleteAllDialog({required this.plan});
  final ScheduleDeletePlan plan;

  @override
  State<_DeleteAllDialog> createState() => _DeleteAllDialogState();
}

class _DeleteAllDialogState extends State<_DeleteAllDialog> {
  late bool _backup = widget.plan.unbacked.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final replacement = plan.replacedBackupAt;
    final style = TextButton.styleFrom(
      minimumSize: const Size(64, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    );
    return AlertDialog(
      scrollable: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppTheme.cornerRadius)),
      ),
      title: const Text('일정을 모두 삭제할까요?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '현재 일정 ${plan.items.length}개',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            '${ScheduleLabels.dateTime(plan.firstAt)}\n~ ${ScheduleLabels.dateTime(plan.lastAt)}',
          ),
          const SizedBox(height: 12),
          const Text('보관함과 백업은 그대로예요.'),
          const SizedBox(height: 12),
          if (plan.unbacked.isEmpty)
            const Text('백업에 없는 일정 0개 · 기존 백업에서 되살릴 수 있어요.')
          else ...[
            Text(
              '백업에 없는 일정 ${plan.unbacked.length}개',
              style: theme.textTheme.titleSmall?.copyWith(color: colors.error),
            ),
            for (final item in plan.unbacked) Text('• ${item.title}'),
            const SizedBox(height: 8),
            Text(
              _backup
                  ? '삭제 전에 현재 내용을 기기에 백업해요.'
                  : '백업하지 않으면 이 일정들의 현재 내용은 되살릴 수 없어요.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: _backup ? colors.onSurfaceVariant : colors.error,
              ),
            ),
          ],
          CheckboxListTile(
            key: const ValueKey('schedule-delete-backup'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('지우기 전에 기기에 백업하기'),
            value: _backup,
            onChanged: (value) => setState(() => _backup = value ?? false),
          ),
          if (_backup && replacement != null)
            Text(
              '직접 백업은 최근 3개까지 보관해요. '
              '${ScheduleLabels.dateTime(replacement)}의 가장 오래된 직접 백업만 '
              '새 백업으로 교체돼요. 읽지 못해 보관한 백업은 유지돼요.',
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.error),
            ),
          const SizedBox(height: 8),
          const Text('삭제는 되돌릴 수 없어요. 복원하려면 백업이 필요해요.'),
        ],
      ),
      actions: [
        TextButton(
          style: style,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        TextButton(
          key: const ValueKey('schedule-confirm-delete-all'),
          style: style.copyWith(
            foregroundColor: WidgetStatePropertyAll(colors.error),
          ),
          onPressed: () => Navigator.of(context).pop(_backup),
          child: Text('${plan.items.length}개 모두 삭제'),
        ),
      ],
    );
  }
}
