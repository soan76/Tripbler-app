import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/schedule/schedule_delete_plan.dart';
import '../../providers/schedule/schedule_server_backup_provider.dart';
import '../../providers/schedule/schedule_server_backup_state.dart';
import '../../utils/schedule/schedule_labels.dart';
import 'schedule_impact_dialog.dart';
import 'schedule_server_backup_view.dart';

/// 일정 삭제 확인창 문구(설계 2026-12-05 5-2·5-4, docs/mockups/schedule.md 4-2).
abstract final class ScheduleTrashConfirm {
  static const String singleTitle = '일정을 지울까요?';
  static String allTitle(int count) => '일정 $count개를 지울까요?';

  static const String saveServerLabel = '서버에 저장하기';
  static const String trashText = '휴지통으로 옮겨요. 30일 동안 되살릴 수 있어요.';
  static const String serverText =
      '서버에 저장하고 타임라인에서 지워요. 휴지통에는 넣지 않아요. '
      '보관함 › 서버 저장에서 되살릴 수 있어요.';
  static const String trashButton = '휴지통으로 옮기기';
  static const String serverButton = '서버에 저장하고 지우기';

  static const String signedOutText = '로그인하면 서버에 저장할 수 있어요';
  static const String loadingText = '서버 목록을 확인하는 중이에요';
  static const String consentTitle = '일정을 서버에 저장할까요?';

  /// 서버 저장이 실패해 지우지 않았을 때의 안내(4-1 오류 문구).
  static String serverFailureText(Object error) =>
      ScheduleServerBackupView.failureText(error, action: '서버에 저장하지');

  /// 확인창을 열기 전에 부른다. 로그인했으면 서버 목록(동의·개수)을 불러오기 시작한다
  /// (로그아웃이면 아무것도 하지 않는다). 확인창은 불러오는 동안 칸을 꺼 둔다.
  static void loadServer(WidgetRef ref) {
    unawaited(ref.read(scheduleServerBackupProvider.notifier).ensureLoaded());
  }
}

/// 일정 하나([single])·전체 삭제 공용 확인창. 취소·바깥 누르기·뒤로 가기는 null, 확인하면
/// `서버에 저장하기`를 골랐는지(true면 동의까지 받았다).
Future<bool?> showScheduleTrashConfirm(
  BuildContext context, {
  required ScheduleDeletePlan plan,
  required bool single,
}) {
  return showDialog<bool>(
    context: context,
    builder: (_) => _ScheduleTrashDialog(plan: plan, single: single),
  );
}

class _ScheduleTrashDialog extends ConsumerStatefulWidget {
  const _ScheduleTrashDialog({required this.plan, required this.single});

  final ScheduleDeletePlan plan;
  final bool single;

  @override
  ConsumerState<_ScheduleTrashDialog> createState() =>
      _ScheduleTrashDialogState();
}

class _ScheduleTrashDialogState extends ConsumerState<_ScheduleTrashDialog> {
  bool _saveServer = false;

  /// 동의 창을 띄운 동안(확인을 두 번 누르지 않게).
  bool _asking = false;

  /// 서버에 저장할 수 없는 이유. 저장할 수 있으면 null.
  static String? _unavailable(ScheduleServerBackupState server) =>
      switch (server.status) {
        ScheduleServerBackupStatus.signedOut =>
          ScheduleTrashConfirm.signedOutText,
        ScheduleServerBackupStatus.idle ||
        ScheduleServerBackupStatus.loading => ScheduleTrashConfirm.loadingText,
        ScheduleServerBackupStatus.failed =>
          ScheduleServerBackupView.loadFailureTitle(server.failure),
        ScheduleServerBackupStatus.ready =>
          server.isFull ? ScheduleServerBackupView.fullText : null,
      };

  Future<void> _confirm() async {
    final server = ref.read(scheduleServerBackupProvider);
    if (!_saveServer) {
      Navigator.of(context).pop(false);
      return;
    }
    // 칸을 켠 채 보고 눌렀는데 그 사이 서버에 저장할 수 없게 됐으면 휴지통으로 보내지 않는다.
    // 칸을 끄고 바뀐 안내를 보인 뒤 다시 고르게 한다.
    if (_unavailable(server) != null) {
      setState(() => _saveServer = false);
      return;
    }
    if (!server.consented) {
      setState(() => _asking = true);
      final agreed = await confirmScheduleImpact(
        context,
        title: ScheduleTrashConfirm.consentTitle,
        lines: const [
          ScheduleImpactLine('지우는 일정의 제목·날짜·시간·장소·메모가 로그인한 계정의 서버로 보내져요.'),
          ScheduleImpactLine('서버에서는 암호화해 보관하고, 보관함 › 서버 저장에서 언제든 지울 수 있어요.'),
          ScheduleImpactLine('동의하지 않으면 서버에 저장하지 않아요. 휴지통으로는 옮길 수 있어요.'),
        ],
        confirmLabel: '동의하고 저장',
        // 지우는 동작이 아니므로 확인 버튼을 오류색으로 보이지 않는다.
        destructive: false,
      );
      if (!mounted) return;
      setState(() => _asking = false);
      // 동의하지 않으면 아무것도 지우지 않고 이 확인창으로 돌아온다.
      if (!agreed) return;
      // 동의 창을 보는 사이 서버 목록이 바뀌었으면(가득 참 등) 바뀐 안내를 보고 다시 고르게 한다.
      if (_unavailable(ref.read(scheduleServerBackupProvider)) != null) return;
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final server = ref.watch(scheduleServerBackupProvider);
    // 칸을 켠 뒤 서버에 저장할 수 없게 되면(로그아웃·가득 참·불러오기 실패) 칸을 끈다. 다시
    // 쓸 수 있게 돼도 저절로 켜지지 않는다(보이는 칸과 확인 결과가 늘 같게).
    ref.listen(scheduleServerBackupProvider, (_, next) {
      if (_saveServer && _unavailable(next) != null) {
        setState(() => _saveServer = false);
      }
    });
    final unavailable = _unavailable(server);
    final saving = _saveServer && unavailable == null;
    // 다시 받는 중·다른 동작 중에는 서버 저장이 겹치지 않게 끝날 때까지 확인을 막는다.
    final settling = saving && (server.busy || server.refreshing);
    final plan = widget.plan;
    final style = TextButton.styleFrom(
      minimumSize: const Size(64, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    );
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );

    return AlertDialog(
      scrollable: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppTheme.cornerRadius)),
      ),
      title: Text(
        widget.single
            ? ScheduleTrashConfirm.singleTitle
            : ScheduleTrashConfirm.allTitle(plan.items.length),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.single) ...[
            Text(ScheduleLabels.dateTime(plan.items.first.startsAt)),
            Text(plan.items.first.title, style: theme.textTheme.titleMedium),
          ] else
            Text(
              '${ScheduleLabels.dateTime(plan.firstAt)}\n'
              '~ ${ScheduleLabels.dateTime(plan.lastAt)}',
            ),
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const ValueKey('schedule-trash-save-server'),
            value: saving,
            onChanged: unavailable == null && !_asking
                ? (value) => setState(() => _saveServer = value ?? false)
                : null,
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: const Text(ScheduleTrashConfirm.saveServerLabel),
            subtitle: unavailable != null || settling
                ? Text(unavailable ?? ScheduleTrashConfirm.loadingText)
                : null,
          ),
          const SizedBox(height: 8),
          Text(
            saving
                ? ScheduleTrashConfirm.serverText
                : ScheduleTrashConfirm.trashText,
            style: muted,
          ),
        ],
      ),
      actions: [
        TextButton(
          style: style,
          onPressed: _asking ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        TextButton(
          key: const ValueKey('schedule-confirm-trash'),
          style: style.copyWith(
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.disabled) ? null : colors.error,
            ),
          ),
          onPressed: _asking || settling ? null : _confirm,
          child: Text(
            saving
                ? ScheduleTrashConfirm.serverButton
                : ScheduleTrashConfirm.trashButton,
          ),
        ),
      ],
    );
  }
}
