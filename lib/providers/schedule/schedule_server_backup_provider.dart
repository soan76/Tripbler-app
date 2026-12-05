import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/schedule/schedule_backup_rules.dart';
import '../../domain/schedule/schedule_record_label.dart';
import '../../models/schedule/schedule_item.dart';
import '../../models/schedule/schedule_server_backup.dart';
import '../../services/schedule/schedule_payload.dart';
import '../../services/schedule/schedule_server_backup_api.dart';
import '../auth/auth_provider.dart';
import 'schedule_provider.dart';
import 'schedule_server_backup_state.dart';

/// 서버 백업 API. 테스트에서 바꾼다.
final scheduleServerBackupApiProvider = Provider<ScheduleServerBackupApi>(
  (ref) => ScheduleServerBackupApi(),
);

/// 일정 서버 기록(설계 5-3·5-4, docs/mockups/schedule.md 4-1, backend/docs/schedule-backup-api.md).
///
/// 로그인한 동안만 쓴다. 로그아웃·계정 전환이면 상태를 처음으로 돌리고 내려받은 원문을 버린다.
/// 원문은 메모리에만 두고 기기에 저장하지 않는다. 늦게 온 응답은 세대 번호로 버린다.
/// 동작 실패는 [ScheduleServerBackupException]·세션 예외를 그대로 던진다(문구는 화면이 고른다).
class ScheduleServerBackupNotifier extends Notifier<ScheduleServerBackupState> {
  int _generation = 0;

  /// 마지막 만들기 요청. 같은 원문으로 다시 보내면 같은 요청 번호를 쓴다(두 번 만들지 않게).
  /// 만들기가 성공해도 남긴다: 서버 저장 뒤 기기 저장이 실패해 같은 일정을 다시 지우면 서버는
  /// 같은 요청 번호로 이미 만든 기록을 돌려준다. 원문이 다르면 새 번호를 쓴다.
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

  /// 동의 여부·목록만 받는다. 원문은 줄을 열 때 [openEntry]로 받는다(최대 50개를 한 번에 받으면
  /// 서버 호출 한도에 걸린다). 준비된 목록이 있으면 그대로 보이며 다시 받는다. 실패하면 마지막 목록을 남긴다.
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
      if (!ref.mounted || generation != _generation) return;
      state = ScheduleServerBackupState(
        status: ScheduleServerBackupStatus.ready,
        consented: consented,
        maxBackups: list.maxBackups,
        maxPayloadBytes: list.maxPayloadBytes,
        entries: List.unmodifiable([
          for (final summary in list.backups)
            ScheduleServerBackupEntry(summary: summary),
        ]),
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

  /// [id] 줄을 연다. 원문이 없으면 그 줄만 내려받아 상태에 넣고 돌려준다. 이미 받았거나 다시
  /// 받아도 소용없는 줄은 그대로 돌려준다. 다른 요청 중이거나 줄이 없어졌으면 null.
  Future<ScheduleServerBackupEntry?> openEntry(String id) async {
    final entry = state.byId(id);
    if (entry != null && (entry.isDownloaded || !entry.canRetry)) return entry;
    if (entry == null || !state.isReady || state.busy || state.refreshing) {
      return null;
    }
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

  /// 원문 하나를 내려받는다. 실패하면 실패 이유를 단 원문 없는 줄로 둔다(목록은 보인다).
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

  /// [items]를 서버 기록으로 저장한다(설계 5-4). 원문은 휴지통 없는 버전 3, 이름은
  /// [ScheduleRecordLabel]. 동의하지 않은 계정은 [consent]가 true일 때만 동의를 먼저 기록한다.
  /// 크기 한도를 넘으면 413, 기록이 가득 찼으면 409 [ScheduleServerBackupException]을 보내기 전에 던진다.
  Future<void> saveRecord(
    List<ScheduleItem> items, {
    bool consent = false,
  }) async {
    _ensureIdle();
    if (items.isEmpty) throw StateError('저장할 일정이 없습니다.');
    if (!state.consented && !consent) throw StateError('서버 전송 동의가 필요합니다.');

    final raw = SchedulePayload.encodeForServer(items);
    // 서버 한도를 넘으면 동의 기록·전송 전에 막는다(서버도 같은 이유로 413·409를 준다).
    if (items.length > ScheduleServerBackupApi.maxItems ||
        utf8.encode(raw).length > state.maxPayloadBytes) {
      throw const ScheduleServerBackupException(
        message: '서버 백업 한도를 넘었어요.',
        statusCode: 413,
        code: ScheduleServerBackupApi.tooLargeCode,
      );
    }
    // 지난 요청과 같은 원문을 다시 보내면 같은 요청 번호를 쓴다. 응답만 끊겼거나 서버 저장 뒤
    // 기기 저장이 실패해 다시 지우는 경우라 서버에는 이미 있을 수 있으므로(그래서 목록이 가득 차
    // 보여도) 가득 참으로 막지 않는다. 서버는 같은 요청 번호면 이미 만든 기록을 돌려준다.
    final pending = _pending;
    final retry = pending != null && pending.raw == raw;
    if (!retry && state.isFull) {
      throw const ScheduleServerBackupException(
        message: '서버 기록이 가득 찼어요.',
        statusCode: 409,
        code: ScheduleServerBackupApi.limitReachedCode,
      );
    }
    final label = ScheduleRecordLabel.of(items);
    final requestId = retry
        ? pending.requestId
        : ScheduleServerBackupApi.newRequestId();
    _pending = (raw: raw, requestId: requestId);
    final generation = _generation;

    // 목록 다시 불러오기를 기다리지 않는다. 이 저장은 일정 저장 차례 안에서 불리므로 기다리면
    // 기기 저장(타임라인에서 빼기)이 동의·목록 조회 두 번만큼 늦어진다.
    await _action(reloadInBackground: true, () async {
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
            label: label,
          ),
        );
      } on ScheduleServerBackupException catch (error) {
        // 다른 기기에서 동의를 철회했다. 다시 불러오기가 실패해도 다음 저장 때 동의를 묻게 한다.
        if (scheduleServerBackupFailureOf(error) ==
                ScheduleServerBackupFailure.consentRequired &&
            ref.mounted &&
            generation == _generation) {
          state = state.copyWith(consented: false);
        }
        rethrow;
      }
    });
  }

  /// 기록 [ids]를 지운다. 하나면 하나 삭제, 여러 개면 여러 개 삭제를 한 번 부른다(하나씩 지우면
  /// 삭제 호출 한도에 걸린다). 끝나면(실패해도) 목록을 다시 불러오고, 실패는 그대로 던진다.
  Future<void> delete(Set<String> ids) => _action(() async {
    if (ids.isEmpty) return;
    if (ids.length == 1) {
      await _run((auth) => _api.delete(auth, ids.single));
    } else {
      await _run((auth) => _api.deleteMany(auth, ids.toList()));
    }
  });

  /// 불러오는 중·다시 받는 중·동작 중이면 [StateError](요청이 겹치지 않게).
  void _ensureIdle() {
    if (!state.isReady || state.busy || state.refreshing) {
      throw StateError('서버 백업을 불러온 뒤에 할 수 있습니다.');
    }
  }

  /// [action]을 하는 동안 바쁨으로 두고, 끝나면(실패해도) 목록을 다시 불러온다.
  /// [reloadInBackground]면 다시 불러오기를 기다리지 않는다(늦은 응답은 [load]의 세대 번호로 버린다).
  Future<void> _action(
    Future<void> Function() action, {
    bool reloadInBackground = false,
  }) async {
    _ensureIdle();
    final generation = _generation;
    state = state.copyWith(busy: true);
    try {
      await action();
    } finally {
      if (ref.mounted && generation == _generation) {
        state = state.copyWith(busy: false);
        // 다시 불러오기 실패는 목록 화면의 실패 표시로 알린다(동작 결과와 따로).
        final reload = load();
        if (reloadInBackground) {
          unawaited(reload);
        } else {
          await reload;
        }
      }
    }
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
