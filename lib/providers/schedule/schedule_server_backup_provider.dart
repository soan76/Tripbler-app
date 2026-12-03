import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/schedule/schedule_backup_rules.dart';
import '../../models/schedule/schedule_item.dart';
import '../../models/schedule/schedule_server_backup.dart';
import '../../services/schedule/schedule_payload.dart';
import '../../services/schedule/schedule_server_backup_api.dart';
import '../auth/auth_provider.dart';
import 'schedule_backup_provider.dart';
import 'schedule_provider.dart';
import 'schedule_server_backup_state.dart';

/// 서버 백업 API. 테스트에서 바꾼다.
final scheduleServerBackupApiProvider = Provider<ScheduleServerBackupApi>(
  (ref) => ScheduleServerBackupApi(),
);

/// 일정 서버 백업(docs/mockups/schedule.md 4-1, backend/docs/schedule-backup-api.md).
///
/// 로그인한 동안만 쓴다. 로그아웃·계정 전환이면 상태를 처음으로 돌리고 내려받은 원문을 버린다.
/// 원문은 메모리에만 두고 기기에 저장하지 않는다. 늦게 온 응답은 세대 번호로 버린다.
/// 동작 실패는 [ScheduleServerBackupException]·세션 예외를 그대로 던진다(문구는 화면이 고른다).
class ScheduleServerBackupNotifier extends Notifier<ScheduleServerBackupState> {
  int _generation = 0;

  /// 실패한 만들기 요청. 같은 원문으로 다시 보내면 같은 요청 번호를 쓴다(두 번 만들지 않게).
  ({String raw, String requestId})? _pending;

  @override
  ScheduleServerBackupState build() {
    final signedIn = ref.watch(authProvider.select((s) => s.isAuthenticated));
    ref.watch(authProvider.select((s) => s.sessionId));
    _generation++;
    _pending = null;
    return ScheduleServerBackupState(
      status: signedIn
          ? ScheduleServerBackupStatus.idle
          : ScheduleServerBackupStatus.signedOut,
    );
  }

  ScheduleServerBackupApi get _api => ref.read(scheduleServerBackupApiProvider);

  Future<T> _run<T>(Future<T> Function(String authorization) request) =>
      ref.read(authorizedRequestRunnerProvider)<T>(request);

  /// 서버 탭을 열 때 부른다. 처음이면 불러오고, 이미 준비됐으면 지금 목록을 보인 채 다시 받는다
  /// (다른 기기의 변경 반영). 불러오는 중·동작 중이면 겹쳐 보내지 않는다.
  Future<void> ensureLoaded() async {
    final s = state;
    if (s.busy || s.refreshing) return;
    switch (s.status) {
      case ScheduleServerBackupStatus.idle:
      case ScheduleServerBackupStatus.ready:
      case ScheduleServerBackupStatus.failed:
        await load();
      case ScheduleServerBackupStatus.signedOut:
      case ScheduleServerBackupStatus.loading:
        return;
    }
  }

  /// 동의 여부·목록을 받고, 백업마다 원문을 내려받아 읽는다(많아야 3개).
  /// 준비된 목록이 있으면 그대로 보이며 다시 받는다. 실패하면 마지막 목록을 남긴다.
  /// 동작 중이면 하지 않는다(끝난 뒤 동작이 다시 불러온다). 그래야 불러오기 결과가 바쁨을 덮지 않는다.
  Future<void> load() async {
    if (state.status == ScheduleServerBackupStatus.signedOut) return;
    if (state.busy) return;
    final generation = ++_generation;
    state = state.isReady
        ? state.copyWith(refreshing: true)
        : ScheduleServerBackupState(
            status: ScheduleServerBackupStatus.loading,
            consented: state.consented,
            maxBackups: state.maxBackups,
            maxPayloadBytes: state.maxPayloadBytes,
            entries: state.entries,
          );
    try {
      final consented = await _run(_api.fetchConsent);
      final list = await _run(_api.list);
      final entries = await Future.wait(list.backups.map(_download));
      if (!ref.mounted || generation != _generation) return;
      state = ScheduleServerBackupState(
        status: ScheduleServerBackupStatus.ready,
        consented: consented,
        maxBackups: list.maxBackups,
        maxPayloadBytes: list.maxPayloadBytes,
        entries: List.unmodifiable(entries),
      );
    } catch (error) {
      if (!ref.mounted || generation != _generation) return;
      // 마지막으로 불러온 목록은 흐리게 보이도록 남긴다.
      state = state.copyWith(
        status: ScheduleServerBackupStatus.failed,
        failure: scheduleServerBackupFailureOf(error),
        refreshing: false,
      );
    }
  }

  /// 원문을 받지 못한 [id] 줄만 다시 내려받는다. 바뀐 줄을 돌려준다(없어졌으면 null).
  Future<ScheduleServerBackupEntry?> retryDownload(String id) async {
    final entry = state.byId(id);
    if (!state.isReady || state.busy || state.refreshing) return null;
    if (entry == null || !entry.canRetry) return entry;
    final generation = _generation;
    state = state.copyWith(busy: true);
    try {
      final updated = await _download(entry.summary);
      if (!ref.mounted || generation != _generation) return null;
      state = state.copyWith(
        busy: false,
        entries: List.unmodifiable([
          for (final e in state.entries) e.id == id ? updated : e,
        ]),
      );
      return updated;
    } catch (_) {
      if (ref.mounted && generation == _generation) {
        state = state.copyWith(busy: false);
      }
      rethrow;
    }
  }

  /// 원문 하나를 내려받는다. 이 하나만 실패하면 실패 이유를 단 원문 없는 줄로 둔다(목록은 보인다).
  Future<ScheduleServerBackupEntry> _download(
    ScheduleServerBackupSummary summary,
  ) async {
    try {
      final raw = await _run((auth) => _api.fetchPayload(auth, summary.id));
      return ScheduleServerBackupEntry(
        summary: summary,
        raw: raw,
        read: SchedulePayload.decode(raw),
      );
    } on ScheduleServerBackupException catch (error) {
      return ScheduleServerBackupEntry(
        summary: summary,
        failure: scheduleServerBackupFailureOf(error),
      );
    }
  }

  /// 지금 일정이 가장 최근 서버 백업과 같은지(그러면 `지금 백업`을 끈다). 최근 백업 원문을
  /// 받지 못했으면 같은지 알 수 없어 false다(버튼은 켜 두고 화면이
  /// [ScheduleServerBackupState.lastContentUnknown]으로 알린다).
  bool isSameAsLast(ScheduleState schedule) {
    final last = state.entries.firstOrNull;
    return last?.raw != null &&
        last!.raw == SchedulePayload.encode(schedule.data);
  }

  /// 지금 백업을 만들면 서버가 지울 가장 오래된 백업. 아직 한도 아래면 null.
  ScheduleServerBackupEntry? get rotatedOut =>
      state.entries.length >= state.maxBackups ? state.entries.last : null;

  /// 지금 일정을 서버에 백업한다. 동의하지 않은 계정은 [consent]가 true일 때만 동의를 먼저 기록한다.
  Future<void> backupNow({bool consent = false}) async {
    final schedule = ref.read(scheduleProvider);
    _ensureIdle();
    if (!schedule.isReady) throw StateError('일정을 불러오기 전에는 백업할 수 없습니다.');
    if (schedule.items.isEmpty && schedule.archived.isEmpty) {
      throw StateError('백업할 일정이 없습니다.');
    }
    if (!state.consented && !consent) throw StateError('서버 전송 동의가 필요합니다.');

    final raw = SchedulePayload.encode(schedule.data);
    // 서버 한도를 넘으면 동의 기록·전송 전에 막는다(서버도 같은 이유로 413을 준다).
    if (schedule.items.length + schedule.archived.length >
            ScheduleServerBackupApi.maxItems ||
        utf8.encode(raw).length > state.maxPayloadBytes) {
      throw const ScheduleServerBackupException(
        message: '서버 백업 한도를 넘었어요.',
        statusCode: 413,
        code: ScheduleServerBackupApi.tooLargeCode,
      );
    }
    final pending = _pending;
    final requestId = pending != null && pending.raw == raw
        ? pending.requestId
        : ScheduleServerBackupApi.newRequestId();
    _pending = (raw: raw, requestId: requestId);
    final generation = _generation;

    await _action(() async {
      if (!state.consented) {
        await _run(_api.giveConsent);
        state = state.copyWith(consented: true);
      }
      try {
        await _run(
          (auth) => _api.create(
            auth,
            requestId: requestId,
            schemaVersion: SchedulePayload.formatVersion,
            payload: raw,
            deviceLabel: _deviceLabel(),
          ),
        );
      } on ScheduleServerBackupException catch (error) {
        // 다른 기기에서 동의를 철회했다. 다시 불러오기가 실패해도 다음 백업 때 동의를 묻게 한다.
        if (scheduleServerBackupFailureOf(error) ==
                ScheduleServerBackupFailure.consentRequired &&
            ref.mounted &&
            generation == _generation) {
          state = state.copyWith(consented: false);
        }
        rethrow;
      }
      _pending = null;
    });
  }

  Future<void> delete(Set<String> ids) => _action(() async {
    for (final id in ids) {
      await _run((auth) => _api.delete(auth, id));
    }
  });

  /// 서버 백업 끄기: 서버 백업을 모두 지우고 동의 기록도 지운다.
  Future<void> withdraw() => _action(() => _run(_api.withdrawConsent));

  /// 불러오는 중·다시 받는 중·동작 중이면 [StateError](요청이 겹치지 않게).
  void _ensureIdle() {
    if (!state.isReady || state.busy || state.refreshing) {
      throw StateError('서버 백업을 불러온 뒤에 할 수 있습니다.');
    }
  }

  /// [action]을 하는 동안 바쁨으로 두고, 끝나면(실패해도) 목록을 다시 불러온다.
  Future<void> _action(Future<void> Function() action) async {
    _ensureIdle();
    final generation = _generation;
    state = state.copyWith(busy: true);
    try {
      await action();
    } finally {
      if (ref.mounted && generation == _generation) {
        state = state.copyWith(busy: false);
        // 다시 불러오기 실패는 목록 화면의 실패 표시로 알린다(동작 결과와 따로).
        await load();
      }
    }
  }

  /// [removedIds] 서버 백업을 지우면 더는 되살릴 수 없게 되는 일정. 남는 서버 백업과 기기
  /// 백업에 있는 일정은 잃지 않는 것으로 본다. 원문을 받지 못한 백업은 셈에서 빠지므로
  /// 정확한지는 [deleteImpact]의 `uncertain`으로 확인한다.
  List<ScheduleItem> lostIfDeleted(Set<String> removedIds) {
    final device = ref.read(scheduleBackupProvider).entries;
    final readable = state.entries.where((e) => e.isReadable);
    return ScheduleBackupRules.lostIfDeleted(
      current: ref.read(scheduleProvider).data,
      removed: [
        for (final e in readable)
          if (removedIds.contains(e.id)) e.read!.data,
      ],
      kept: [
        for (final e in readable)
          if (!removedIds.contains(e.id)) e.read!.data,
        for (final e in device)
          if (e.isReadable) e.read.data,
      ],
    );
  }

  /// [removedIds]를 지울 때 잃는 일정과, 원문을 받지 못한 백업 때문에 그 셈을 믿을 수 없는지.
  /// 지우는 백업의 내용을 모르면 잃는 일정을 모르고, 남는 백업의 내용을 모르면 잃는다고 센
  /// 일정이 실제로는 그 백업에 있을 수 있다.
  ({List<ScheduleItem> lost, bool uncertain}) deleteImpact(
    Set<String> removedIds,
  ) {
    final lost = lostIfDeleted(removedIds);
    final unknown = state.entries.where((e) => e.isContentUnknown);
    final uncertain =
        unknown.any((e) => removedIds.contains(e.id)) ||
        (lost.isNotEmpty && unknown.any((e) => !removedIds.contains(e.id)));
    return (lost: lost, uncertain: uncertain);
  }

  /// [backupId] 서버 백업에서 [itemIds] 일정을 지금 타임라인에 더한다. 서버 백업은 그대로 남는다.
  Future<int> restore(String backupId, Set<String> itemIds) async {
    final schedule = ref.read(scheduleProvider);
    if (!schedule.isReady) throw StateError('일정을 불러오기 전에는 되살릴 수 없습니다.');
    final entry = state.byId(backupId);
    if (entry == null || !entry.isReadable) throw StateError('되살릴 백업이 없습니다.');
    final picked = entry.items.where((i) => itemIds.contains(i.id)).toList();
    if (picked.isEmpty) return 0;
    final added = ScheduleBackupRules.prepareRestore(
      schedule.data,
      picked,
      now: ref.read(scheduleClockProvider)(),
    );
    await ref.read(scheduleProvider.notifier).addAll(added);
    return added.length;
  }

  static String? _deviceLabel() => switch (defaultTargetPlatform) {
    TargetPlatform.android => 'Android',
    TargetPlatform.iOS => 'iOS',
    _ => null,
  };
}

final scheduleServerBackupProvider =
    NotifierProvider<ScheduleServerBackupNotifier, ScheduleServerBackupState>(
      ScheduleServerBackupNotifier.new,
    );
