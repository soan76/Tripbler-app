import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config/api_config.dart';
import '../../models/duty_free/duty_free_rules.dart';

/// 면세 규칙을 받지 못했고 저장된 규칙도 없다.
class DutyFreeRulesException implements Exception {
  const DutyFreeRulesException(this.message);

  final String message;

  @override
  String toString() => 'DutyFreeRulesException: $message';
}

/// 서버 면세 규칙(`GET /api/v1/duty-free/rules`)을 받고 마지막 성공값을 기기에 둔다.
///
/// 받지 못하면 저장된 규칙을 `stale`로 돌려주고, 그것도 없으면 [DutyFreeRulesException].
/// 공개 API라 인증 헤더를 붙이지 않는다(만료 토큰을 붙이면 공개 경로도 401이 난다).
/// 환율은 받지 않는다(DutyFreeRatesService).
class DutyFreeRulesService {
  DutyFreeRulesService({
    http.Client? client,
    Future<SharedPreferences> Function()? prefs,
    DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _prefs = prefs ?? SharedPreferences.getInstance,
       _now = now ?? DateTime.now;

  static const Duration _timeout = Duration(seconds: 15);

  /// 나라별 저장 키 앞부분. 값은 `{"receivedAt": ISO, "rules": 서버 응답}`이다.
  static const String cacheKeyPrefix = 'dutyFree.rules.v1';

  final http.Client _client;
  final Future<SharedPreferences> Function() _prefs;
  final DateTime Function() _now;

  static String cacheKey(String country) => '$cacheKeyPrefix.$country';

  Future<DutyFreeRules> fetch({String country = 'KR'}) async {
    try {
      final response = await _client
          .get(ApiConfig.dutyFreeRulesUri(country: country))
          .timeout(_timeout);
      if (response.statusCode != 200) {
        throw DutyFreeRulesException('응답 코드 ${response.statusCode}');
      }
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      final receivedAt = _now();
      final rules = DutyFreeRules.fromJson(json, receivedAt: receivedAt);
      await _save(country, json, receivedAt);
      return rules;
    } catch (_) {
      final cached = await _load(country);
      if (cached != null) return cached;
      throw const DutyFreeRulesException('면세 규칙을 받지 못했고 저장된 규칙도 없습니다.');
    }
  }

  /// 저장에 실패해도 받은 규칙은 쓴다(다음 실패 때 저장값이 없을 뿐이다).
  Future<void> _save(String country, Object? json, DateTime receivedAt) async {
    try {
      await (await _prefs()).setString(
        cacheKey(country),
        jsonEncode({'receivedAt': receivedAt.toIso8601String(), 'rules': json}),
      );
    } catch (_) {}
  }

  /// 저장된 규칙. 없거나 읽을 수 없으면 null.
  Future<DutyFreeRules?> _load(String country) async {
    try {
      final raw = (await _prefs()).getString(cacheKey(country));
      if (raw == null) return null;
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      final at = json['receivedAt'];
      final receivedAt = at is String ? DateTime.tryParse(at) : null;
      if (receivedAt == null) return null;
      return DutyFreeRules.fromJson(
        json['rules'],
        receivedAt: receivedAt,
        stale: true,
      );
    } catch (_) {
      return null;
    }
  }

  void dispose() => _client.close();
}
