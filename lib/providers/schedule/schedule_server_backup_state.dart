import '../../models/schedule/schedule_data.dart';
import '../../models/schedule/schedule_item.dart';
import '../../models/schedule/schedule_server_backup.dart';
import '../../services/schedule/schedule_server_backup_api.dart';

/// 서버 백업 하나와 내려받은 원문을 읽은 결과. 원문을 받지 못했으면 [read]가 null이고
/// [failure]가 그 이유다(내용 미확인).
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
  bool get isReadable => read?.status == ScheduleReadStatus.ok;

  /// 원문을 받지 못해 안에 어떤 일정이 있는지 모른다.
  bool get isContentUnknown => read == null;

  /// 다시 받으면 될 수도 있는 실패(서버가 복호화하지 못한 백업은 다시 받아도 같다).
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
    }
  }
  return ScheduleServerBackupFailure.server;
}

class ScheduleServerBackupState {
  const ScheduleServerBackupState({
    required this.status,
    this.failure,
    this.consented = false,
    this.maxBackups = 3,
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

  /// 백업·삭제·동의 철회·원문 다시 받기 중.
  final bool busy;

  /// 준비된 목록을 그대로 보이면서 다시 받는 중(stale-while-revalidate).
  final bool refreshing;

  bool get isReady => status == ScheduleServerBackupStatus.ready;

  /// 가장 최근 서버 백업의 원문을 받지 못해 지금 일정과 같은지 알 수 없다.
  bool get lastContentUnknown => entries.firstOrNull?.isContentUnknown ?? false;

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
