import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/schedule/schedule_data.dart';
import '../../providers/schedule/schedule_provider.dart';
import '../../providers/schedule/schedule_server_backup_provider.dart';
import '../../providers/schedule/schedule_server_backup_state.dart';
import '../../repositories/auth/auth_exceptions.dart';
import '../../screens/auth/login_screen.dart';
import '../../screens/schedule_backup_detail_screen.dart';
import '../../services/schedule/schedule_server_backup_api.dart';
import '../../utils/schedule/schedule_labels.dart';
import 'schedule_backup_parts.dart';
import 'schedule_device_backup_view.dart';
import 'schedule_impact_dialog.dart';

/// 서버 백업 목록(docs/mockups/schedule.md 4-1, 목업 schedule-backup.html 서버 탭).
///
/// 로그인해야 쓰고, 처음 백업할 때 서버 전송 동의를 받는다. 서버에는 직접 백업만 최근 3개 둔다.
class ScheduleServerBackupView extends ConsumerStatefulWidget {
  const ScheduleServerBackupView({super.key});

  static const String consentTitle = '일정을 서버에 백업할까요?';
  static const String signedOutText = '로그인하면 일정을 서버에 백업하고\n다른 기기에서도 되살릴 수 있어요.';

  /// 동작 실패 안내.
  static String failureText(Object error, {required String action}) {
    if (error is SessionExpiredException) return '로그인이 만료됐어요. 다시 로그인해 주세요';
    return switch (scheduleServerBackupFailureOf(error)) {
      ScheduleServerBackupFailure.offline => '인터넷에 연결되지 않아 $action 못했어요',
      ScheduleServerBackupFailure.unavailable => '지금은 서버 백업을 쓸 수 없어요',
      ScheduleServerBackupFailure.rateLimited => _rateLimitedText(error),
      ScheduleServerBackupFailure.tooLarge =>
        '일정이 너무 많아 서버에 백업할 수 없어요. 기기 백업은 쓸 수 있어요',
      ScheduleServerBackupFailure.consentRequired =>
        '다른 기기에서 서버 백업을 껐어요. 다시 백업하려면 동의해 주세요',
      ScheduleServerBackupFailure.unsupportedVersion =>
        '서버가 아직 이 앱의 일정 형식을 받지 않아요. 기기 백업은 쓸 수 있어요',
      ScheduleServerBackupFailure.unreadable => '서버에서 백업을 읽을 수 없어요',
      ScheduleServerBackupFailure.server => '$action 못했어요. 다시 시도해 주세요',
    };
  }

  static String _rateLimitedText(Object error) {
    final wait = error is ScheduleServerBackupException
        ? error.retryAfter
        : null;
    if (wait == null || wait.inSeconds <= 0) return '요청이 많아요. 잠시 뒤 다시 시도해 주세요';
    final minutes = (wait.inSeconds / 60).ceil();
    return wait.inSeconds < 60
        ? '요청이 많아요. ${wait.inSeconds}초 뒤 다시 시도해 주세요'
        : '요청이 많아요. 약 $minutes분 뒤 다시 시도해 주세요';
  }

  /// 목록을 불러오지 못했을 때의 제목.
  static String loadFailureTitle(ScheduleServerBackupFailure? failure) =>
      switch (failure) {
        ScheduleServerBackupFailure.offline => '인터넷에 연결되지 않아 서버 백업을 불러오지 못했어요',
        ScheduleServerBackupFailure.unavailable => '지금은 서버 백업을 쓸 수 없어요',
        ScheduleServerBackupFailure.rateLimited => '요청이 많아요. 잠시 뒤 다시 시도해 주세요',
        _ => '서버 백업을 불러오지 못했어요',
      };

  static String summary(ScheduleServerBackupEntry entry) {
    final read = entry.read;
    if (read == null) {
      return switch (entry.failure) {
        ScheduleServerBackupFailure.unreadable => '서버에서 내용을 읽을 수 없는 백업이에요',
        ScheduleServerBackupFailure.offline => '인터넷에 연결되지 않아 내용을 받지 못했어요',
        ScheduleServerBackupFailure.rateLimited => '요청이 많아 내용을 받지 못했어요',
        _ => '내용을 내려받지 못했어요',
      };
    }
    return switch (read.status) {
      ScheduleReadStatus.newerVersion => '새 버전 앱에서 만든 형식이라 이 버전에서는 읽을 수 없어요',
      ScheduleReadStatus.corrupt => '내용이 손상돼 읽을 수 없어요',
      ScheduleReadStatus.ok =>
        '되살릴 수 있는 일정 ${entry.items.length}개'
            '${read.unreadable > 0 ? ' · 읽지 못한 항목 ${read.unreadable}개' : ''}',
    };
  }

  @override
  ConsumerState<ScheduleServerBackupView> createState() =>
      _ScheduleServerBackupViewState();
}

class _ScheduleServerBackupViewState
    extends ConsumerState<ScheduleServerBackupView> {
  @override
  void initState() {
    super.initState();
    // 탭을 열 때 한 번 불러온다(로그인 전이면 아무것도 하지 않는다).
    Future.microtask(() {
      if (mounted) {
        ref.read(scheduleServerBackupProvider.notifier).ensureLoaded();
      }
    });
  }

  void _show(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  ScheduleServerBackupNotifier get _notifier =>
      ref.read(scheduleServerBackupProvider.notifier);

  List<ScheduleImpactLine> _deleteImpact(List<ScheduleServerBackupEntry> list) {
    final (:lost, :uncertain) = _notifier.deleteImpact({
      for (final e in list) e.id,
    });
    return [
      const ScheduleImpactLine('지금 일정·보관함과 기기 백업은 바뀌지 않아요.'),
      if (uncertain)
        const ScheduleImpactLine(
          '내용을 받지 못한 서버 백업이 있어 잃는 일정을 확인할 수 없어요.',
          warning: true,
        )
      else if (list.every((e) => !e.isReadable))
        const ScheduleImpactLine('읽을 수 있는 일정이 없는 백업이라 되살릴 내용은 없어요.')
      else
        ScheduleDeviceBackupView.lostImpact(
          lost.length,
          lost.map((i) => i.title),
        ),
      const ScheduleImpactLine('서버에서 지운 백업은 되돌릴 수 없어요.'),
    ];
  }

  Future<void> _backupNow(ScheduleServerBackupState server) async {
    if (!server.consented) {
      final ok = await confirmScheduleImpact(
        context,
        title: ScheduleServerBackupView.consentTitle,
        lines: const [
          ScheduleImpactLine('일정 제목·날짜·시간·장소·메모가 로그인한 계정의 서버로 보내져요.'),
          ScheduleImpactLine('서버에서는 암호화해 보관하고, 이 화면에서 언제든 지울 수 있어요.'),
          ScheduleImpactLine('동의하지 않으면 기기 백업만 쓸 수 있어요.'),
        ],
        confirmLabel: '동의하고 백업',
        // 지우는 동작이 아니므로 확인 버튼을 오류색으로 보이지 않는다.
        destructive: false,
      );
      if (!ok || !mounted) return;
    }
    final out = _notifier.rotatedOut;
    if (out != null) {
      final ok = await confirmScheduleImpact(
        context,
        title: '서버 백업이 이미 ${server.maxBackups}개예요',
        lines: [
          ScheduleImpactLine(
            '새로 만들면 가장 오래된 서버 백업(${ScheduleLabels.dateTime(out.summary.createdAt)}, '
            '${ScheduleServerBackupView.summary(out)})이 지워져요.',
          ),
          ..._deleteImpact([out]).skip(1).take(1),
        ],
        confirmLabel: '백업하고 지우기',
      );
      if (!ok || !mounted) return;
    }
    try {
      await _notifier.backupNow(consent: true);
      if (mounted) _show('서버에 일정을 백업했어요');
    } on SessionChangedException {
      return;
    } catch (error) {
      if (mounted) {
        _show(ScheduleServerBackupView.failureText(error, action: '백업하지'));
      }
    }
  }

  Future<void> _delete(List<ScheduleServerBackupEntry> targets) async {
    final ok = await confirmScheduleImpact(
      context,
      title: targets.length > 1
          ? '서버 백업 ${targets.length}개를 모두 삭제할까요?'
          : '서버 백업 · ${ScheduleLabels.dateTime(targets.single.summary.createdAt)}을(를) 삭제할까요?',
      lines: _deleteImpact(targets),
      confirmLabel: targets.length > 1 ? '모두 삭제' : '삭제',
    );
    if (!ok || !mounted) return;
    try {
      await _notifier.delete({for (final e in targets) e.id});
      if (mounted) _show('서버 백업을 삭제했어요');
    } on SessionChangedException {
      return;
    } catch (error) {
      if (mounted) {
        _show(ScheduleServerBackupView.failureText(error, action: '삭제하지'));
      }
    }
  }

  Future<void> _retry(ScheduleServerBackupEntry entry) async {
    try {
      final updated = await _notifier.retryDownload(entry.id);
      if (mounted && updated != null && updated.isContentUnknown) {
        _show(ScheduleServerBackupView.summary(updated));
      }
    } on SessionChangedException {
      return;
    } catch (error) {
      if (mounted) {
        _show(ScheduleServerBackupView.failureText(error, action: '받지'));
      }
    }
  }

  Future<void> _withdraw(ScheduleServerBackupState server) async {
    final ok = await confirmScheduleImpact(
      context,
      title: '서버 백업을 끌까요?',
      lines: [
        if (server.entries.isNotEmpty)
          ScheduleImpactLine(
            '서버 백업 ${server.entries.length}개가 모두 지워지고 되돌릴 수 없어요.',
            warning: true,
          ),
        const ScheduleImpactLine('서버 전송 동의도 철회돼요. 다시 쓰려면 다시 동의해야 해요.'),
        const ScheduleImpactLine('지금 일정·보관함과 기기 백업은 바뀌지 않아요.'),
      ],
      confirmLabel: '끄고 모두 삭제',
    );
    if (!ok || !mounted) return;
    try {
      await _notifier.withdraw();
      if (mounted) _show('서버 백업을 껐어요');
    } on SessionChangedException {
      return;
    } catch (error) {
      if (mounted) {
        _show(ScheduleServerBackupView.failureText(error, action: '끄지'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // 탭을 연 채 로그인하거나 계정이 바뀌면 상태가 처음(idle)으로 돌아간다. 그때 다시 불러온다.
    ref.listen(scheduleServerBackupProvider.select((s) => s.status), (_, next) {
      if (next != ScheduleServerBackupStatus.idle) return;
      Future.microtask(() {
        if (mounted) _notifier.ensureLoaded();
      });
    });
    final server = ref.watch(scheduleServerBackupProvider);
    final schedule = ref.watch(scheduleProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    const lead = ScheduleBackupLead(
      '로그인한 계정의 서버에 암호화해 저장돼요. 일정 제목·날짜·시간·장소·메모가 서버로 보내져요. '
      '기기를 바꿔도 되살릴 수 있어요. 서버 백업은 최근 3개까지 남아요.',
    );

    if (server.status == ScheduleServerBackupStatus.signedOut) {
      // 목업처럼 안내와 `로그인`만 둔다(큰 글자에서도 버튼이 첫 화면에 보이게).
      return ListView(
        children: [
          ScheduleBackupMessage(
            title: ScheduleServerBackupView.signedOutText,
            actionLabel: '로그인',
            actionIcon: Icons.login,
            onAction: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
            ),
          ),
        ],
      );
    }

    final failed = schedule.status == ScheduleLoadStatus.failed;
    final hasItems = schedule.items.isNotEmpty || schedule.archived.isNotEmpty;
    final same = server.isReady && _notifier.isSameAsLast(schedule);
    // 다시 받는 동안에는 낡은 목록으로 판단하지 않게 동작만 끄고 목록은 그대로 보인다.
    final idle = server.isReady && !server.busy && !server.refreshing;
    final canBackup = idle && schedule.isReady && hasItems && !same;
    final entries = server.entries;
    final loading =
        server.status == ScheduleServerBackupStatus.loading ||
        server.status == ScheduleServerBackupStatus.idle;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        lead,
        ScheduleBackupActions(
          backupKey: const ValueKey('schedule-server-backup-now'),
          deleteAllKey: const ValueKey('schedule-server-backup-delete-all'),
          onBackup: canBackup ? () => _backupNow(server) : null,
          onDeleteAll: idle && entries.isNotEmpty
              ? () => _delete(entries)
              : null,
        ),
        if (failed)
          const ScheduleBackupNotice(
            '일정을 불러오지 못해 지금은 백업하거나 되살릴 수 없어요. 일정 화면에서 다시 시도해 주세요.',
            error: true,
          )
        else if (server.isReady && !hasItems)
          const ScheduleBackupNotice('백업할 일정이 없어요.')
        else if (same)
          const ScheduleBackupNotice('지금 일정이 마지막 서버 백업과 같아요.')
        else if (server.isReady && server.lastContentUnknown)
          const ScheduleBackupNotice(
            '마지막 서버 백업 내용을 받지 못해 지금 일정과 같은지 확인할 수 없어요.',
          )
        else if (server.isReady && !server.consented)
          const ScheduleBackupNotice('처음 백업할 때 서버 전송 동의를 받아요.'),
        if (loading)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (server.busy || server.refreshing)
          // 백업·삭제·다시 받기 중에는 목록을 밀어내지 않게 얇은 진행 막대만 보인다.
          const LinearProgressIndicator(minHeight: 4)
        else if (server.status == ScheduleServerBackupStatus.failed)
          ScheduleBackupMessage(
            title: ScheduleServerBackupView.loadFailureTitle(server.failure),
            icon: server.failure == ScheduleServerBackupFailure.offline
                ? Icons.cloud_off
                : Icons.error_outline,
            error: true,
            actionLabel: '다시 시도',
            onAction: _notifier.load,
          )
        else if (entries.isEmpty)
          ScheduleBackupMessage(
            title: '서버 백업이 없어요.',
            detail: canBackup ? '지금 백업을 누르면 지금 일정의 복사본을 서버에 만들어요.' : null,
          ),
        // 불러오기에 실패해도 마지막으로 불러온 목록은 흐리게 남긴다(누를 수 없음).
        if (entries.isNotEmpty && !loading)
          Opacity(
            opacity: server.isReady && !server.busy ? 1 : 0.5,
            child: Column(
              children: [
                Divider(height: 1, color: colorScheme.outlineVariant),
                for (final entry in entries) ...[
                  ScheduleBackupRow(
                    stamp: ScheduleLabels.dateTime(entry.summary.createdAt),
                    // 탭 이름이 이미 "서버 백업"이라 줄에는 만든 기기만 적는다.
                    tag: entry.summary.deviceLabel == null
                        ? '서버 백업'
                        : '${entry.summary.deviceLabel}에서 백업',
                    summary: ScheduleServerBackupView.summary(entry),
                    summaryWarning:
                        !entry.isReadable || entry.read!.unreadable > 0,
                    onOpen: idle
                        ? () => ScheduleBackupDetailScreen.openServer(
                            context,
                            entry.id,
                          )
                        : null,
                    onDelete: idle ? () => _delete([entry]) : null,
                    retryable: entry.canRetry,
                    onRetry: idle ? () => _retry(entry) : null,
                  ),
                  Divider(height: 1, color: colorScheme.outlineVariant),
                ],
              ],
            ),
          ),
        // 드물게 쓰는 되돌릴 수 없는 동작이라 목록과 떨어진 맨 아래에 설명과 함께 둔다.
        if (server.consented && server.isReady)
          Padding(
            // 버튼 글자가 설명 첫 글자(왼쪽 20)와 줄을 맞추도록 바깥 12 + 안쪽 8.
            padding: const EdgeInsets.fromLTRB(12, 48, 12, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    '서버 백업을 끄면 서버에 있는 백업을 모두 지우고 서버 전송 동의를 철회해요.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                TextButton(
                  key: const ValueKey('schedule-server-backup-withdraw'),
                  onPressed: idle ? () => _withdraw(server) : null,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    foregroundColor: colorScheme.error,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  child: const Text('서버 백업 끄기'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
