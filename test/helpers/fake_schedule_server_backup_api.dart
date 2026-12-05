import 'dart:async';

import 'package:tripbler/models/schedule/schedule_server_backup.dart';
import 'package:tripbler/services/schedule/schedule_server_backup_api.dart';

/// 메모리 안의 가짜 서버 기록([maxBackups]개가 차면 409, 같은 requestId는 한 번만 만든다).
class FakeScheduleServerBackupApi extends ScheduleServerBackupApi {
  FakeScheduleServerBackupApi({
    this.consented = false,
    this.maxBackups = 50,
    this.maxPayloadBytes = ScheduleServerBackupList.defaultMaxPayloadBytes,
  });

  bool consented;
  final int maxBackups;
  final int maxPayloadBytes;

  /// 새 것부터: (요약, 원문, 요청 번호).
  final backups =
      <({ScheduleServerBackupSummary summary, String raw, String requestId})>[];

  /// 부른 순서(메서드 이름).
  final calls = <String>[];
  final requestIds = <String>[];

  /// 다음 [method] 호출에서 던질 오류(한 번만).
  final failNext = <String, Object>{};

  /// 있으면 목록 응답을 이 완료까지 붙잡는다.
  Completer<void>? holdList;

  /// 있으면 원문 응답을 이 완료까지 붙잡는다.
  Completer<void>? holdPayload;

  /// 있으면 삭제(하나·여러 개) 응답을 이 완료까지 붙잡는다.
  Completer<void>? holdDelete;

  /// 마지막 만들기 요청의 원문과 이름.
  ({String payload, String? label})? lastCreate;

  /// 여러 개 삭제에 받은 id 목록(부른 순서).
  final deleteManyRequests = <List<String>>[];

  int _sequence = 0;

  void seed(
    String raw, {
    DateTime? createdAt,
    String? deviceLabel,
    String? label,
  }) {
    final id = 'srv-${_sequence++}';
    backups.insert(0, (
      summary: ScheduleServerBackupSummary(
        id: id,
        createdAt: createdAt ?? DateTime(2026, 11, 28, 8, _sequence),
        schemaVersion: 2,
        itemCount: 1,
        archivedCount: 0,
        deviceLabel: deviceLabel,
        label: label,
      ),
      raw: raw,
      requestId: 'seed-$id',
    ));
  }

  void _enter(String method) {
    calls.add(method);
    final error = failNext.remove(method);
    if (error != null) throw error;
  }

  static ScheduleServerBackupException network() =>
      const ScheduleServerBackupException(message: 'offline');

  static ScheduleServerBackupException status(
    int code, {
    Duration? retry,
    String? errorCode,
  }) => ScheduleServerBackupException(
    message: 'fail',
    statusCode: code,
    code: errorCode,
    retryAfter: retry,
  );

  @override
  Future<bool> fetchConsent(String authorization) async {
    _enter('fetchConsent');
    return consented;
  }

  @override
  Future<void> giveConsent(String authorization) async {
    _enter('giveConsent');
    consented = true;
  }

  @override
  Future<void> withdrawConsent(String authorization) async {
    _enter('withdrawConsent');
    consented = false;
    backups.clear();
  }

  @override
  Future<ScheduleServerBackupList> list(String authorization) async {
    _enter('list');
    final hold = holdList;
    if (hold != null) await hold.future;
    return ScheduleServerBackupList(
      maxBackups: maxBackups,
      maxPayloadBytes: maxPayloadBytes,
      backups: [for (final b in backups) b.summary],
    );
  }

  @override
  Future<ScheduleServerBackupSummary> create(
    String authorization, {
    required String requestId,
    required int schemaVersion,
    required String payload,
    String? deviceLabel,
    String? label,
  }) async {
    lastCreate = (payload: payload, label: label);
    // 실패한 요청의 번호도 남긴다(다시 보낼 때 같은 번호인지 본다).
    requestIds.add(requestId);
    _enter('create');
    final same = backups.where((b) => b.requestId == requestId).firstOrNull;
    if (same != null) return same.summary;
    if (backups.length >= maxBackups) {
      throw status(409, errorCode: ScheduleServerBackupApi.limitReachedCode);
    }
    seed(payload, deviceLabel: deviceLabel, label: label);
    final created = backups.first;
    backups[0] = (
      summary: created.summary,
      raw: created.raw,
      requestId: requestId,
    );
    return created.summary;
  }

  @override
  Future<String> fetchPayload(String authorization, String backupId) async {
    _enter('fetchPayload');
    final hold = holdPayload;
    if (hold != null) await hold.future;
    return backups.firstWhere((b) => b.summary.id == backupId).raw;
  }

  @override
  Future<void> delete(String authorization, String backupId) async {
    _enter('delete');
    final hold = holdDelete;
    if (hold != null) await hold.future;
    backups.removeWhere((b) => b.summary.id == backupId);
  }

  @override
  Future<List<String>> deleteMany(
    String authorization,
    List<String> backupIds,
  ) async {
    deleteManyRequests.add(List.of(backupIds));
    _enter('deleteMany');
    final hold = holdDelete;
    if (hold != null) await hold.future;
    final deleted = [
      for (final id in backupIds)
        if (backups.any((b) => b.summary.id == id)) id,
    ];
    backups.removeWhere((b) => deleted.contains(b.summary.id));
    return deleted;
  }
}
