import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/schedule/schedule_delete_plan.dart';
import '../../providers/schedule/schedule_provider.dart';
import '../../utils/schedule/schedule_labels.dart';

/// 일정 탭 상단 전체 삭제 버튼과 확인 흐름. 모든 일정을 휴지통으로 옮긴다. 삭제 판단은
/// Notifier가 맡는다.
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
    String? message;
    try {
      final ids = {for (final i in ref.read(scheduleProvider).items) i.id};
      final plan = await schedules.prepareDelete(ids);
      if (!mounted) return;
      setState(() => _confirming = true);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => _DeleteAllDialog(plan: plan),
      );
      if (confirmed != true || !mounted) return;
      setState(() => _confirming = false);
      await schedules.deleteItems(plan);
      message = '일정 ${plan.items.length}개를 휴지통으로 옮겼어요';
    } on ScheduleDeleteChanged {
      message = '일정이 바뀌었어요. 다시 확인해 주세요';
    } catch (_) {
      message = '저장에 실패해 삭제하지 못했어요. 다시 시도해 주세요';
    } finally {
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

class _DeleteAllDialog extends StatelessWidget {
  const _DeleteAllDialog({required this.plan});
  final ScheduleDeletePlan plan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = TextButton.styleFrom(
      minimumSize: const Size(64, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    );
    return AlertDialog(
      scrollable: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppTheme.cornerRadius)),
      ),
      title: Text('일정 ${plan.items.length}개를 지울까요?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${ScheduleLabels.dateTime(plan.firstAt)}\n~ ${ScheduleLabels.dateTime(plan.lastAt)}',
          ),
          const SizedBox(height: 12),
          const Text('휴지통으로 옮겨요. 30일 동안 되살릴 수 있어요.'),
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
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('휴지통으로 옮기기'),
        ),
      ],
    );
  }
}
