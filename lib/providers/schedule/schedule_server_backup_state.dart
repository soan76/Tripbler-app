import '../../models/schedule/schedule_data.dart';
import '../../models/schedule/schedule_item.dart';
import '../../models/schedule/schedule_server_backup.dart';
import '../../services/schedule/schedule_server_backup_api.dart';

/// 서버 기록 하나와 내려받은 원문을 읽은 결과. 목록만 받은 직후에는 [raw]·[failure]가 모두
/// null이고(내려받기 전), 줄을 열 때 원문을 받는다. 받지 못했으면 [failure]가 그 이유다.
class ScheduleServerBackupEntry {
  const ScheduleServerBackupEntry({
    required this.summary,
    this.raw,
    this.read,
    this.failure,
  });

  final ScheduleServerBackupSummary summary;
  final String? raw;
  final ScheduleReadResult? read;
  final ScheduleServerBackupFailure? failure;

  String get id => summary.id;

  /// 원문을 내려받았다(읽을 수 있는지는 [isReadable]).
  bool get isDownloaded => raw != null;
  bool get isReadable => read?.status == ScheduleReadStatus.ok;

  /// 원문이 없어(내려받기 전·실패) 안에 어떤 일정이 있는지 모른다.
  bool get isContentUnknown => read == null;

  /// 내려받을 수 있다(서버가 복호화하지 못한 백업은 다시 받아도 같다).
  bool get canRetry =>
      isContentUnknown && failure != ScheduleServerBackupFailure.unreadable;
  List<ScheduleItem> get items => read?.data.items ?? const [];
}

enum ScheduleServerBackupStatus {
  /// 로그인 전. 서버 요청을 하지 않는다.
  signedOut,

  /// 로그인했지만 아직 불러오지 않았다(서버 탭을 열 때 불러온다).
  idle,
  loading,
  ready,
  failed,
}

/// 불러오기·동작 실패의 종류(화면 문구를 고른다).
enum ScheduleServerBackupFailure {
  offline,
  unavailable,
  rateLimited,

  /// 413: 원문 크기·일정 수가 서버 한도를 넘었다(다시 보내도 같다).
  tooLarge,

  /// 403: 동의 기록이 없다(다른 기기에서 철회 등).
  consentRequired,

  /// 400: 서버가 아직 모르는 원문 형식 버전이다.
  unsupportedVersion,

  /// 500: 서버가 저장된 백업을 복호화하지 못했다(다시 받아도 같다).
  unreadable,

  /// 409: 서버 기록이 최대 개수(50개)로 가득 찼다. 기록을 지워야 새로 만들 수 있다.
  limitReached,
  server,
}

ScheduleServerBackupFailure scheduleServerBackupFailureOf(Object error) {
  if (error is ScheduleServerBackupException) {
    if (error.isNetworkError) return ScheduleServerBackupFailure.offline;
    switch (error.statusCode) {
      case 503:
        return ScheduleServerBackupFailure.unavailable;
      case 429:
        return ScheduleServerBackupFailure.rateLimited;
      case 413:
        return ScheduleServerBackupFailure.tooLarge;
    }
    switch (error.code) {
      case ScheduleServerBackupApi.consentRequiredCode:
        return ScheduleServerBackupFailure.consentRequired;
      case ScheduleServerBackupApi.unsupportedVersionCode:
        return ScheduleServerBackupFailure.unsupportedVersion;
      case ScheduleServerBackupApi.unreadableCode:
        return ScheduleServerBackupFailure.unreadable;
      case ScheduleServerBackupApi.limitReachedCode:
        return ScheduleServerBackupFailure.limitReached;
    }
  }
  return ScheduleServerBackupFailure.server;
}

class ScheduleServerBackupState {
  /// 서버 기록 최대 개수(backend `ScheduleBackupPolicy.MAX_BACKUPS`). 목록 응답 값을 따른다.
  static const int defaultMaxBackups = 50;

  const ScheduleServerBackupState({
    required this.status,
    this.failure,
    this.consented = false,
    this.maxBackups = defaultMaxBackups,
    this.maxPayloadBytes = ScheduleServerBackupList.defaultMaxPayloadBytes,
    this.entries = const [],
    this.busy = false,
    this.refreshing = false,
  });

  final ScheduleServerBackupStatus status;
  final ScheduleServerBackupFailure? failure;

  /// 이 계정이 지금 문구 버전으로 서버 전송에 동의했는지.
  final bool consented;
  final int maxBackups;
  final int maxPayloadBytes;

  /// 새 것부터.
  final List<ScheduleServerBackupEntry> entries;

  /// 저장·삭제·원문 내려받기 중.
  final bool busy;

  /// 준비된 목록을 그대로 보이면서 다시 받는 중(stale-while-revalidate).
  final bool refreshing;

  bool get isReady => status == ScheduleServerBackupStatus.ready;

  /// 기록이 최대 개수라 새로 저장할 수 없다(서버는 409).
  bool get isFull => entries.length >= maxBackups;

  ScheduleServerBackupEntry? byId(String id) =>
      entries.where((e) => e.id == id).firstOrNull;

  ScheduleServerBackupState copyWith({
    ScheduleServerBackupStatus? status,
    ScheduleServerBackupFailure? failure,
    bool clearFailure = false,
    bool? consented,
    List<ScheduleServerBackupEntry>? entries,
    bool? busy,
    bool? refreshing,
  }) => ScheduleServerBackupState(
    status: status ?? this.status,
    failure: clearFailure ? null : failure ?? this.failure,
    consented: consented ?? this.consented,
    maxBackups: maxBackups,
    maxPayloadBytes: maxPayloadBytes,
    entries: entries ?? this.entries,
    busy: busy ?? this.busy,
    refreshing: refreshing ?? this.refreshing,
  );
}
