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
import 'schedule_impact_dialog.dart';

/// 서버 백업 목록(docs/mockups/schedule.md 4-1, 목업 schedule-backup.html 서버 탭).
///
/// 로그인해야 쓴다. 기록은 삭제 확인창의 "서버에 저장하기"로만 생기고(설계 5-4), 최대 50개다.
/// 목록은 메타데이터만 받고, 줄을 누를 때 그 원문만 내려받는다(설계 5-3).
// TODO(Task 7): 선택 모드·여러 개 삭제·문구는 보관함 화면 작업에서 다시 만든다.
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
      ScheduleServerBackupFailure.limitReached => fullText,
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

  static const String fullText = '서버 저장이 가득 찼어요. 오래된 기록을 지워 주세요';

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
        null => '일정 ${entry.summary.itemCount + entry.summary.archivedCount}개',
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

  Future<void> _delete(List<ScheduleServerBackupEntry> targets) async {
    final ok = await confirmScheduleImpact(
      context,
      title: targets.length > 1
          ? '서버 백업 ${targets.length}개를 모두 삭제할까요?'
          : '서버 백업 · ${ScheduleLabels.dateTime(targets.single.summary.createdAt)}을(를) 삭제할까요?',
      lines: const [
        ScheduleImpactLine('지금 일정·휴지통과 기기 백업은 바뀌지 않아요.'),
        ScheduleImpactLine('서버에서 지운 기록은 되돌릴 수 없어요.'),
      ],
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

  /// 줄을 열면 그 원문만 내려받고, 읽었으면 되살리기 화면을 연다.
  Future<void> _open(ScheduleServerBackupEntry entry) async {
    try {
      final opened = await _notifier.openEntry(entry.id);
      if (!mounted || opened == null) return;
      if (opened.read == null) {
        _show(ScheduleServerBackupView.summary(opened));
        return;
      }
      await ScheduleBackupDetailScreen.openServer(context, opened.id);
    } on SessionChangedException {
      return;
    } catch (error) {
      if (mounted) {
        _show(ScheduleServerBackupView.failureText(error, action: '받지'));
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
      '기기를 바꿔도 되살릴 수 있어요. 서버 기록은 50개까지 남아요.',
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
    // 다시 받는 동안에는 낡은 목록으로 판단하지 않게 동작만 끄고 목록은 그대로 보인다.
    final idle = server.isReady && !server.busy && !server.refreshing;
    final entries = server.entries;
    final loading =
        server.status == ScheduleServerBackupStatus.loading ||
        server.status == ScheduleServerBackupStatus.idle;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        lead,
        if (failed)
          const ScheduleBackupNotice(
            '일정을 불러오지 못해 지금은 되살릴 수 없어요. 일정 화면에서 다시 시도해 주세요.',
            error: true,
          )
        else if (server.isReady && server.isFull)
          const ScheduleBackupNotice(
            ScheduleServerBackupView.fullText,
            error: true,
          ),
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
          const ScheduleBackupMessage(
            title: '서버 기록이 없어요.',
            detail: '일정을 지울 때 "서버에 저장하기"를 고르면 여기에 남아요.',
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
                    tag: entry.summary.label ?? '기록',
                    summary: ScheduleServerBackupView.summary(entry),
                    summaryWarning:
                        entry.failure != null ||
                        (entry.read != null &&
                            (!entry.isReadable || entry.read!.unreadable > 0)),
                    onOpen: idle ? () => _open(entry) : null,
                    onDelete: idle ? () => _delete([entry]) : null,
                  ),
                  Divider(height: 1, color: colorScheme.outlineVariant),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
