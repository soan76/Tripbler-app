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
import 'schedule_server_selection.dart';

/// 보관함의 서버 저장 탭(설계 5-3, docs/mockups/schedule.md 4-2, 목업 schedule-backup.html).
///
/// 로그인해야 쓴다. 기록은 삭제 확인창의 "서버에 저장하기"로만 생기고(설계 5-4), 최대 50개다.
/// 목록은 메타데이터만 받고, 줄을 누를 때 그 원문만 내려받는다. 줄마다 `삭제`가 있고, 길게 누르면
/// 선택 모드가 되어 여러 개를 한 번에 지운다. 선택 모드는 탭을 바꾸거나 화면을 나가면(이 위젯이
/// 사라지면) 끝난다.
class ScheduleServerBackupView extends ConsumerStatefulWidget {
  const ScheduleServerBackupView({super.key, this.onPickingChanged});

  /// 선택 모드 화면이 나타나거나(true) 사라질 때(false) 알린다. 보관함 화면은 선택 모드 동안
  /// 자기 앱 바와 탭을 숨기고, 이 목록의 선택 막대가 그 자리를 대신한다(목업 pickView).
  final ValueChanged<bool>? onPickingChanged;

  static const String signedOutText =
      '로그인하면 여행 일정을 서버에 기록으로 남기고\n다른 기기에서도 꺼내 쓸 수 있어요.';
  static const String emptyText = '서버에 저장한 기록이 없어요.';

  /// 동작 실패 안내.
  static String failureText(Object error, {required String action}) {
    if (error is SessionExpiredException) return '로그인이 만료됐어요. 다시 로그인해 주세요';
    return switch (scheduleServerBackupFailureOf(error)) {
      ScheduleServerBackupFailure.offline => '인터넷에 연결되지 않아 $action 못했어요',
      ScheduleServerBackupFailure.unavailable => '지금은 서버 저장을 쓸 수 없어요',
      ScheduleServerBackupFailure.rateLimited => _rateLimitedText(error),
      ScheduleServerBackupFailure.tooLarge => '일정이 너무 많아 서버에 저장할 수 없어요',
      ScheduleServerBackupFailure.consentRequired =>
        '다른 기기에서 서버 저장을 껐어요. 다시 저장하려면 동의해 주세요',
      ScheduleServerBackupFailure.unsupportedVersion =>
        '서버가 아직 이 앱의 일정 형식을 받지 않아요',
      ScheduleServerBackupFailure.unreadable => '서버에서 기록을 읽을 수 없어요',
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

  static const String fullText = '서버 저장이 50개로 가득 찼어요. 오래된 기록을 지워 주세요';

  /// 목록을 불러오지 못했을 때의 제목.
  static String loadFailureTitle(ScheduleServerBackupFailure? failure) =>
      switch (failure) {
        ScheduleServerBackupFailure.offline =>
          '인터넷에 연결되지 않아 서버 저장 목록을 불러오지 못했어요',
        ScheduleServerBackupFailure.unavailable => '지금은 서버 저장을 쓸 수 없어요',
        ScheduleServerBackupFailure.rateLimited => '요청이 많아요. 잠시 뒤 다시 시도해 주세요',
        _ => '서버 저장 목록을 불러오지 못했어요',
      };

  /// 기록 이름. 이름 없이 만든 예전 기록은 "기록".
  static String labelOf(ScheduleServerBackupEntry entry) =>
      entry.summary.label ?? '기록';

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

  /// 고른 기록 id. null이면 선택 모드가 아니다.
  Set<String>? _picked;

  /// 마지막으로 [ScheduleServerBackupView.onPickingChanged]에 알린 값.
  bool _reportedPicking = false;

  /// 선택 모드 화면을 보일 수 있는지(build의 판단과 같다).
  bool _showsPicking(Set<String>? picked) {
    if (picked == null) return false;
    final server = ref.read(scheduleServerBackupProvider);
    final loading =
        server.status == ScheduleServerBackupStatus.loading ||
        server.status == ScheduleServerBackupStatus.idle;
    return !loading && server.entries.isNotEmpty;
  }

  void _reportPicking(bool picking) {
    if (picking == _reportedPicking) return;
    _reportedPicking = picking;
    widget.onPickingChanged?.call(picking);
  }

  /// 선택 상태를 바꾸고, 같은 프레임에 보관함 화면의 앱 바도 바뀌게 바로 알린다.
  void _setPicked(Set<String>? picked) {
    setState(() => _picked = picked);
    _reportPicking(_showsPicking(picked));
  }

  /// 기록 하나를 지운다(줄마다 `삭제`). 잃는 일정 계산 없이 되돌릴 수 없다고만 알린다.
  Future<void> _deleteOne(ScheduleServerBackupEntry entry) async {
    final ok = await confirmScheduleImpact(
      context,
      title: '"${ScheduleServerBackupView.labelOf(entry)}"을(를) 삭제할까요?',
      lines: const [
        ScheduleImpactLine('지금 일정과 휴지통은 바뀌지 않아요.'),
        ScheduleImpactLine('이 기록을 지우면 되돌릴 수 없어요.'),
      ],
      confirmLabel: '삭제',
    );
    if (!ok || !mounted) return;
    await _delete({entry.id}, done: '기록을 삭제했어요');
  }

  /// 고른 기록을 여러 개 삭제 한 번으로 지운다. 실패하면 선택 모드를 그대로 둔다.
  Future<void> _deletePicked(List<ScheduleServerBackupEntry> entries) async {
    final picked = _picked ?? const {};
    final targets = [
      for (final e in entries)
        if (picked.contains(e.id)) e,
    ];
    if (targets.isEmpty) return;
    final ok = await confirmServerRecordsDelete(
      context,
      labels: [for (final e in targets) ScheduleServerBackupView.labelOf(e)],
      all: targets.length == entries.length,
    );
    if (!ok || !mounted) return;
    final deleted = await _delete({
      for (final e in targets) e.id,
    }, done: '서버 기록 ${targets.length}개를 삭제했어요');
    if (deleted && mounted) _setPicked(null);
  }

  /// [ids]를 지우고 결과를 알린다. 지웠으면 true.
  Future<bool> _delete(Set<String> ids, {required String done}) async {
    try {
      await _notifier.delete(ids);
      if (mounted) _show(done);
      return true;
    } on SessionChangedException {
      return false;
    } catch (error) {
      if (mounted) {
        _show(ScheduleServerBackupView.failureText(error, action: '삭제하지'));
      }
      return false;
    }
  }

  void _startPicking(ScheduleServerBackupEntry entry) => _setPicked({entry.id});

  void _togglePick(String id) {
    final picked = {...?_picked};
    if (!picked.remove(id)) picked.add(id);
    _setPicked(picked);
  }

  void _endPicking() => _setPicked(null);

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
    // 로그아웃·계정 전환이면 선택 모드도 끝낸다(다른 계정의 기록을 고른 채 남지 않게).
    ref.listen(scheduleServerBackupProvider.select((s) => s.status), (_, next) {
      if (next != ScheduleServerBackupStatus.idle &&
          next != ScheduleServerBackupStatus.signedOut) {
        return;
      }
      if (_picked != null) _setPicked(null);
      if (next != ScheduleServerBackupStatus.idle) return;
      Future.microtask(() {
        if (mounted) _notifier.ensureLoaded();
      });
    });
    // 다시 불러온 목록에 없는 기록은 고른 것에서 뺀다. 고른 것이 모두 사라졌으면 선택 모드를 끝낸다.
    ref.listen(scheduleServerBackupProvider.select((s) => s.entries), (
      _,
      entries,
    ) {
      final picked = _picked;
      if (picked == null) return;
      final ids = {for (final e in entries) e.id};
      final kept = picked.where(ids.contains).toSet();
      if (kept.length == picked.length && entries.isNotEmpty) return;
      _setPicked(
        entries.isEmpty || (picked.isNotEmpty && kept.isEmpty) ? null : kept,
      );
    });
    final server = ref.watch(scheduleServerBackupProvider);
    final schedule = ref.watch(scheduleProvider);
    final colorScheme = Theme.of(context).colorScheme;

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

    final picked = _picked;
    final picking = picked != null && !loading && entries.isNotEmpty;
    if (picking != _reportedPicking) {
      // 다시 불러오기 등으로 선택 화면을 보일 수 있는지가 바뀌면 다음 프레임에 알린다.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reportPicking(_showsPicking(_picked));
      });
    }
    if (picking) return _buildPicking(entries, picked, idle: idle);

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        ScheduleBackupLead(
          '일정을 지울 때 서버에 저장한 여행 기록이에요. 지우기 전에는 사라지지 않아요. '
          '최대 ${server.maxBackups}개.'
          '${entries.length > 1 ? '\n기록을 길게 누르면 여러 개를 골라 지울 수 있어요.' : ''}',
        ),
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
          // 저장·삭제·다시 받기 중에는 목록을 밀어내지 않게 얇은 진행 막대만 보인다.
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
            title: ScheduleServerBackupView.emptyText,
            detail: '일정을 지울 때 "서버에 저장하기"를 켜면 여기에 남아요.',
          ),
        // 불러오기에 실패해도 마지막으로 불러온 목록은 흐리게 남긴다(누를 수 없음).
        if (entries.isNotEmpty && !loading)
          Opacity(
            opacity: server.isReady && !server.busy ? 1 : 0.5,
            child: Column(
              children: [
                Divider(height: 1, color: colorScheme.outlineVariant),
                for (final entry in entries) ...[
                  ScheduleBackupRow.record(
                    label: ScheduleServerBackupView.labelOf(entry),
                    stamp: ScheduleLabels.dateTime(entry.summary.createdAt),
                    summary: ScheduleServerBackupView.summary(entry),
                    summaryWarning:
                        entry.failure != null ||
                        (entry.read != null &&
                            (!entry.isReadable || entry.read!.unreadable > 0)),
                    onOpen: idle ? () => _open(entry) : null,
                    onLongPress: idle ? () => _startPicking(entry) : null,
                    onDelete: idle ? () => _deleteOne(entry) : null,
                  ),
                  Divider(height: 1, color: colorScheme.outlineVariant),
                ],
              ],
            ),
          ),
      ],
    );
  }

  /// 선택 모드: 위 막대(앱 바 자리), 고르는 줄, 아래 `삭제 (N)`. 뒤로 가기는 화면 대신 선택 모드를 닫는다.
  /// 다시 불러온 목록에 없는 id는 고른 것으로 세지 않는다.
  Widget _buildPicking(
    List<ScheduleServerBackupEntry> entries,
    Set<String> picked, {
    required bool idle,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final ids = {for (final e in entries) e.id};
    final count = picked.where(ids.contains).length;
    final allPicked = count == entries.length;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _endPicking();
      },
      child: Column(
        children: [
          ScheduleServerSelectionBar(
            count: count,
            allPicked: allPicked,
            onClose: _endPicking,
            // 보관함 화면이 앱 바를 숨겼을 때만 상태 표시줄 자리까지 채운다.
            primary: widget.onPickingChanged != null,
            // 삭제·다시 받기 중에는 고른 것을 바꾸지 않는다(보낸 요청과 화면이 어긋나지 않게).
            onToggleAll: idle
                ? () => _setPicked(allPicked ? <String>{} : ids)
                : null,
          ),
          if (!idle) const LinearProgressIndicator(minHeight: 4),
          Expanded(
            child: ListView.separated(
              itemCount: entries.length,
              separatorBuilder: (_, _) =>
                  Divider(height: 1, color: colorScheme.outlineVariant),
              itemBuilder: (context, index) {
                final entry = entries[index];
                return ScheduleServerPickRow(
                  label: ScheduleServerBackupView.labelOf(entry),
                  detail:
                      '${ScheduleLabels.dateTime(entry.summary.createdAt)} · '
                      '일정 ${entry.summary.itemCount + entry.summary.archivedCount}개',
                  picked: picked.contains(entry.id),
                  onToggle: idle ? () => _togglePick(entry.id) : null,
                );
              },
            ),
          ),
          ScheduleServerSelectionFooter(
            count: count,
            onDelete: idle ? () => _deletePicked(entries) : null,
          ),
        ],
      ),
    );
  }
}
