/// 서버 백업 목록 항목(원문 없음). backend/docs/schedule-backup-api.md 1-2.
class ScheduleServerBackupSummary {
  const ScheduleServerBackupSummary({
    required this.id,
    required this.createdAt,
    required this.schemaVersion,
    required this.itemCount,
    required this.archivedCount,
    this.deviceLabel,
    this.label,
  });

  final String id;

  /// 서버가 만든 시각(기기 시간대로 바꿔 둔다).
  final DateTime createdAt;
  final int schemaVersion;
  final int itemCount;
  final int archivedCount;

  /// `Android`·`iOS` 또는 없음.
  final String? deviceLabel;

  /// 기록 이름(설계 5-5). 이름 없이 만든 기록·서버가 복호화하지 못한 이름은 null.
  final String? label;

  /// 형식이 틀리면 null. `label`이 문자열이 아니면 이름만 버린다.
  static ScheduleServerBackupSummary? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['backupId'];
    final createdAt = json['createdAt'];
    final schemaVersion = json['schemaVersion'];
    final itemCount = json['itemCount'];
    final archivedCount = json['archivedCount'];
    final deviceLabel = json['deviceLabel'];
    final label = json['label'];
    if (id is! String ||
        id.isEmpty ||
        createdAt is! String ||
        schemaVersion is! int ||
        itemCount is! int ||
        archivedCount is! int ||
        (deviceLabel != null && deviceLabel is! String)) {
      return null;
    }
    final parsed = DateTime.tryParse(createdAt);
    if (parsed == null) return null;
    return ScheduleServerBackupSummary(
      id: id,
      createdAt: parsed.toLocal(),
      schemaVersion: schemaVersion,
      itemCount: itemCount,
      archivedCount: archivedCount,
      deviceLabel: deviceLabel as String?,
      label: label is String ? label : null,
    );
  }
}

/// 서버 백업 목록 응답.
class ScheduleServerBackupList {
  const ScheduleServerBackupList({
    required this.maxBackups,
    required this.backups,
    this.maxPayloadBytes = defaultMaxPayloadBytes,
  });

  /// 서버가 `maxPayloadBytes`를 주지 않을 때 쓰는 원문 한도(512 KiB).
  static const int defaultMaxPayloadBytes = 512 * 1024;

  final int maxBackups;

  /// 원문(UTF-8) 최대 크기. 넘으면 서버가 413으로 거절한다.
  final int maxPayloadBytes;

  /// 새 것부터.
  final List<ScheduleServerBackupSummary> backups;
}
