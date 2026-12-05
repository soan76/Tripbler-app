import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/schedule/schedule_delete_plan.dart';
import '../../providers/schedule/schedule_provider.dart';
import '../../providers/schedule/schedule_server_backup_provider.dart';
import 'schedule_trash_confirm_dialog.dart';

/// 일정 탭 상단 전체 삭제 버튼과 확인 흐름(설계 2026-12-05 5-2·5-4). 모든 일정을 휴지통으로
/// 옮기거나, `서버에 저장하기`를 고르면 서버에 저장한 뒤 타임라인에서만 지운다. 삭제 판단은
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
    // 서버 저장 실패를 기기 저장 실패와 나눈다(서버 저장이 실패하면 지우지 않는다).
    Object? serverError;
    // 서버 저장은 성공했는데 기기 저장이 실패한 경우를 알린다(다시 지우면 같은 기록을 쓴다).
    var serverSaved = false;
    try {
      final ids = {for (final i in ref.read(scheduleProvider).items) i.id};
      // 확인창을 열기 전의 타임라인으로 계획을 만들어, 확인 뒤 바뀌었는지 비교한다.
      final plan = await schedules.prepareDelete(ids);
      if (!mounted) return;
      ScheduleTrashConfirm.loadServer(ref);
      setState(() => _confirming = true);
      final saveServer = await showScheduleTrashConfirm(
        context,
        plan: plan,
        single: false,
      );
      if (saveServer == null || !mounted) return;
      setState(() => _confirming = false);
      final server = ref.read(scheduleServerBackupProvider.notifier);
      await schedules.deleteItems(
        plan,
        saveToServer: saveServer
            ? () async {
                try {
                  await server.saveRecord(plan.items, consent: true);
                  serverSaved = true;
                } catch (error) {
                  serverError = error;
                  rethrow;
                }
              }
            : null,
      );
      message = saveServer
          ? '일정 ${plan.items.length}개를 서버에 저장하고 지웠어요'
          : '일정 ${plan.items.length}개를 휴지통으로 옮겼어요';
    } on ScheduleDeleteChanged {
      message = '일정이 바뀌었어요. 다시 확인해 주세요';
    } catch (_) {
      final error = serverError;
      message = error != null
          ? ScheduleTrashConfirm.serverFailureText(error)
          : serverSaved
          ? ScheduleTrashConfirm.serverSavedLocalFailedText
          : '저장에 실패해 삭제하지 못했어요. 다시 시도해 주세요';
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
