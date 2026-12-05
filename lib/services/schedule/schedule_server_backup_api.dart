import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../core/config/api_config.dart';
import '../../core/network/api_exception.dart';
import '../../models/schedule/schedule_server_backup.dart';

/// 서버 백업 API 실패. [ApiException.isNetworkError]면 연결 실패·시간 초과다.
/// 429면 [retryAfter]가 서버의 `Retry-After`다.
class ScheduleServerBackupException extends ApiException {
  const ScheduleServerBackupException({
    required super.message,
    super.statusCode,
    super.code,
    this.retryAfter,
  });

  final Duration? retryAfter;
}

/// 일정 서버 백업 API(backend/docs/schedule-backup-api.md). 토큰은 호출부(인증 실행기)가 넣는다.
///
/// 일정 원문은 서버가 바꾸지 않고 돌려주는 문자열이다. 원문·응답 본문을 로그에 남기지 않는다.
class ScheduleServerBackupApi {
  ScheduleServerBackupApi({
    http.Client? client,
    Duration timeout = defaultTimeout,
  }) : _client = client ?? http.Client(),
       _timeout = timeout;

  /// 원문이 최대 512 KiB라 다른 API보다 넉넉히 둔다.
  static const Duration defaultTimeout = Duration(seconds: 15);

  /// 지금 앱의 동의 문구 버전(서버 `CURRENT_CONSENT_VERSION`과 같다).
  static const int consentVersion = 1;

  /// 백업 하나에 담을 수 있는 일정 수. 목록 응답에 없어 계약 값을 둔다.
  static const int maxItems = 1000;

  /// 서버 오류 코드(backend/docs/schedule-backup-api.md 2절).
  static const String tooLargeCode = 'SCHEDULE_BACKUP_TOO_LARGE';
  static const String consentRequiredCode = 'SCHEDULE_BACKUP_CONSENT_REQUIRED';
  static const String unsupportedVersionCode =
      'UNSUPPORTED_SCHEDULE_BACKUP_VERSION';
  static const String unreadableCode = 'SCHEDULE_BACKUP_UNREADABLE';
  static const String limitReachedCode = 'SCHEDULE_BACKUP_LIMIT_REACHED';

  final http.Client _client;
  final Duration _timeout;

  Future<bool> fetchConsent(String authorization) async {
    final json = await _json(
      'GET',
      ApiConfig.scheduleBackupConsentUri,
      authorization,
    );
    return json['consented'] == true;
  }

  Future<void> giveConsent(String authorization) async {
    await _json(
      'PUT',
      ApiConfig.scheduleBackupConsentUri,
      authorization,
      body: {'consentVersion': consentVersion},
    );
  }

  /// 동의 철회: 서버 백업을 모두 지우고 동의 기록도 지운다(백엔드 계약. 지금 앱은 부르지 않는다).
  Future<void> withdrawConsent(String authorization) async {
    await _send('DELETE', ApiConfig.scheduleBackupConsentUri, authorization);
  }

  Future<ScheduleServerBackupList> list(String authorization) async {
    final json = await _json(
      'GET',
      ApiConfig.scheduleBackupsUri,
      authorization,
    );
    final rawBackups = json['backups'];
    final maxBackups = json['maxBackups'];
    final maxPayloadBytes = json['maxPayloadBytes'];
    if (rawBackups is! List || maxBackups is! int) throw _badResponse();
    return ScheduleServerBackupList(
      maxBackups: maxBackups,
      maxPayloadBytes: maxPayloadBytes is int && maxPayloadBytes > 0
          ? maxPayloadBytes
          : ScheduleServerBackupList.defaultMaxPayloadBytes,
      backups: [
        for (final raw in rawBackups)
          if (ScheduleServerBackupSummary.tryParse(raw) case final summary?)
            summary,
      ],
    );
  }

  /// 원문 [payload]와 기록 이름 [label]로 백업을 만든다. 같은 [requestId]로 다시 보내면 서버가
  /// 새로 만들지 않는다. 이미 최대 개수면 409 [limitReachedCode].
  Future<ScheduleServerBackupSummary> create(
    String authorization, {
    required String requestId,
    required int schemaVersion,
    required String payload,
    String? deviceLabel,
    String? label,
  }) async {
    final json = await _json(
      'POST',
      ApiConfig.scheduleBackupsUri,
      authorization,
      body: {
        'requestId': requestId,
        'schemaVersion': schemaVersion,
        'payload': payload,
        'deviceLabel': ?deviceLabel,
        'label': ?label,
      },
    );
    return ScheduleServerBackupSummary.tryParse(json['backup']) ??
        (throw _badResponse());
  }

  /// 백업 원문을 내려받는다.
  Future<String> fetchPayload(String authorization, String backupId) async {
    final json = await _json(
      'GET',
      ApiConfig.scheduleBackupUri(backupId),
      authorization,
    );
    final payload = json['payload'];
    if (payload is! String) throw _badResponse();
    return payload;
  }

  Future<void> delete(String authorization, String backupId) async {
    await _send('DELETE', ApiConfig.scheduleBackupUri(backupId), authorization);
  }

  /// 고른 기록 [backupIds](1~50개)를 한 번에 지우고 실제로 지운 id를 돌려준다. 없는 id는 서버가
  /// 조용히 건너뛴다(응답에 없음).
  Future<List<String>> deleteMany(
    String authorization,
    List<String> backupIds,
  ) async {
    final json = await _json(
      'POST',
      ApiConfig.scheduleBackupsDeleteUri,
      authorization,
      body: {'backupIds': backupIds},
    );
    final deleted = json['deletedIds'];
    if (deleted is! List) throw _badResponse();
    return [
      for (final id in deleted)
        if (id is String) id,
    ];
  }

  /// 요청 번호(UUID v4). 다시 시도할 때 같은 값을 써서 두 번 만들어지지 않게 한다.
  static String newRequestId([Random? random]) {
    final r = random ?? Random.secure();
    final bytes = List<int>.generate(16, (_) => r.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<Map<String, Object?>> _json(
    String method,
    Uri uri,
    String authorization, {
    Map<String, Object?>? body,
  }) async {
    final response = await _send(method, uri, authorization, body: body);
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, Object?>) return decoded;
    } on FormatException {
      // 아래에서 형식 오류로 던진다.
    }
    throw _badResponse(response.statusCode);
  }

  Future<http.Response> _send(
    String method,
    Uri uri,
    String authorization, {
    Map<String, Object?>? body,
  }) async {
    final request = http.Request(method, uri)
      ..headers['Authorization'] = authorization
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(_timeout);
    } on TimeoutException {
      throw const ScheduleServerBackupException(
        message: '서버 응답이 늦어요. 잠시 뒤 다시 시도해 주세요.',
      );
    } on Exception {
      // 연결 실패·TLS 오류 같은 통신 예외만 네트워크 오류로 바꾼다(프로그램 오류는 그대로).
      throw const ScheduleServerBackupException(message: '인터넷에 연결되지 않았어요.');
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    throw _errorFrom(response);
  }

  static ScheduleServerBackupException _errorFrom(http.Response response) {
    String? code;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map && decoded['code'] is String) {
        code = decoded['code'] as String;
      }
    } catch (_) {
      // 본문이 JSON이 아니면 상태 코드만 쓴다.
    }
    final seconds = int.tryParse(response.headers['retry-after'] ?? '');
    return ScheduleServerBackupException(
      statusCode: response.statusCode,
      code: code,
      message: '서버 백업 요청이 실패했어요.',
      retryAfter: seconds == null || seconds < 0
          ? null
          : Duration(seconds: seconds),
    );
  }

  static ScheduleServerBackupException _badResponse([int? statusCode]) =>
      ScheduleServerBackupException(
        statusCode: statusCode ?? 200,
        message: '서버 응답 형식이 올바르지 않아요.',
      );
}
