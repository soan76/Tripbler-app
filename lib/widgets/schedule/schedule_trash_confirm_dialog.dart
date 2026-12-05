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

  /// 서버 저장이 실패해 지우지 않았을 때의 안내(4-1 오류 문구 + 지우지 않았음).
  static String serverFailureText(Object error) =>
      '${ScheduleServerBackupView.failureText(error, action: '서버에 저장하지')}. '
      '일정은 지우지 않았어요';

  /// 서버 저장은 성공했지만 기기 저장이 실패해 타임라인에서 빼지 못했을 때의 안내.
  /// 다시 지우면 같은 요청 번호로 보내 서버 기록이 늘지 않는다.
  static const String serverSavedLocalFailedText =
      '서버에는 저장됐어요. 기기 저장에 실패해 일정은 지우지 못했어요. 다시 시도해 주세요';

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
          ScheduleImpactLine('동의하지 않으면 일정은 지우지 않고 앞 화면으로 돌아가요.'),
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
    final text = theme.textTheme;
    final style = TextButton.styleFrom(
      minimumSize: const Size(64, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    );
    final muted = text.bodyMedium?.copyWith(color: colors.onSurfaceVariant);

    return AlertDialog(
      // 긴 일정 제목과 큰 글자에서도 버튼까지 닿게 창 전체를 스크롤한다.
      scrollable: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppTheme.cornerRadius)),
      ),
      titleTextStyle: text.titleLarge?.copyWith(color: colors.onSurface),
      title: Text(
        widget.single
            ? ScheduleTrashConfirm.singleTitle
            : ScheduleTrashConfirm.allTitle(plan.items.length),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 무엇을 지우는지: 하나는 시각 아래 제목을 크게, 전체는 기간을 보인다.
          if (widget.single) ...[
            Text(
              ScheduleLabels.dateTime(plan.items.first.startsAt),
              style: muted,
            ),
            const SizedBox(height: 4),
            Text(
              plan.items.first.title,
              style: text.titleMedium?.copyWith(color: colors.onSurface),
            ),
          ] else
            Text(
              '${ScheduleLabels.dateTime(plan.firstAt)}\n'
              '~ ${ScheduleLabels.dateTime(plan.lastAt)}',
              style: text.bodyLarge?.copyWith(color: colors.onSurface),
            ),
          const SizedBox(height: 16),
          CheckboxListTile(
            key: const ValueKey('schedule-trash-save-server'),
            value: saving,
            onChanged: unavailable == null && !_asking
                ? (value) => setState(() => _saveServer = value ?? false)
                : null,
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(
                Radius.circular(AppTheme.cornerRadius),
              ),
            ),
            title: const Text(ScheduleTrashConfirm.saveServerLabel),
            // 칸이 꺼져 있어도 이유는 흐리게 만들지 않고 읽히게 둔다(색을 직접 준다).
            subtitle: unavailable != null || settling
                ? Text(
                    unavailable ?? ScheduleTrashConfirm.loadingText,
                    style: muted,
                  )
                : null,
          ),
          const SizedBox(height: 8),
          // 칸 바로 아래에서 칸의 결과를, 버튼 바로 위에서 버튼이 하는 일을 알린다.
          Text(
            saving
                ? ScheduleTrashConfirm.serverText
                : ScheduleTrashConfirm.trashText,
            style: text.bodyMedium?.copyWith(color: colors.onSurface),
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
