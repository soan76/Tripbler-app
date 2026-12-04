import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/duty_free/duty_free_item.dart';
import '../../models/duty_free/duty_free_travel.dart';

/// 면세 저장소를 열거나 쓰지 못했다.
class DutyFreeStorageException implements Exception {
  const DutyFreeStorageException(this.message);

  final String message;

  @override
  String toString() => 'DutyFreeStorageException: $message';
}

/// 여행·산 물건·나이·추가한 영수증·지난 여행 요약을 기기(shared_preferences)에 저장한다.
///
/// 형식이 틀린 항목은 버리고 나머지는 살린다. 상품명·금액은 로그에 남기지 않는다.
///
/// 저장 형식 [schema] 2(2026-12-04): schema 1에 출생 연도(`birthYear`), 담배 종류
/// (`tobaccoType`), 세율 품목(`taxCategory`), 지난 여행 새 요약 칸을 더했다. 지우거나 뜻을
/// 바꾼 칸은 없어 불러올 때 다시 쓰지 않는다(다음 저장 때 2로 쓰인다). schema 1의 `adult`는
/// 판정에 쓰지 않고 [DutyFreeTrip.legacyAdult]로 보존해 그대로 다시 쓴다.
class DutyFreeStorageService {
  DutyFreeStorageService({Future<SharedPreferences> Function()? prefs})
    : _prefs = prefs ?? SharedPreferences.getInstance;

  static const String storageKey = 'dutyFree.trip.v1';

  /// 지금 쓰는 저장 형식. 값이 없으면 1로 읽는다.
  static const int schema = 2;

  final Future<SharedPreferences> Function() _prefs;

  /// 저장값이 없거나 읽을 수 없으면 빈 여행. 저장소를 열지 못하면 [DutyFreeStorageException].
  Future<DutyFreeTrip> load() async {
    final String? raw;
    try {
      raw = (await _prefs()).getString(storageKey);
    } catch (_) {
      throw const DutyFreeStorageException('면세 저장소를 열지 못했습니다.');
    }
    if (raw == null) return DutyFreeTrip.empty;
    return decode(raw);
  }

  Future<void> save(DutyFreeTrip trip) async {
    final bool saved;
    try {
      saved = await (await _prefs()).setString(storageKey, encode(trip));
    } catch (_) {
      throw const DutyFreeStorageException('면세 기록을 저장하지 못했습니다.');
    }
    if (!saved) throw const DutyFreeStorageException('면세 기록을 저장하지 못했습니다.');
  }

  static String encode(DutyFreeTrip trip) => jsonEncode({
    'schema': schema,
    'birthYear': ?trip.birthYear,
    'adult': ?trip.legacyAdult,
    if (trip.travel != null) 'travel': trip.travel!.toJson(),
    'items': [for (final i in trip.items) i.toJson()],
    'receiptKeys': trip.receiptKeys.toList(),
    'pastTrips': [for (final p in trip.pastTrips) p.toJson()],
  });

  static DutyFreeTrip decode(String raw) {
    Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      return DutyFreeTrip.empty;
    }
    if (json is! Map) return DutyFreeTrip.empty;
    final rawItems = json['items'];
    final keys = json['receiptKeys'];
    final rawPast = json['pastTrips'];
    final seen = <String>{};
    final items = [
      if (rawItems is List)
        for (final e in rawItems)
          if (DutyFreeItem.fromJson(e) case final item?)
            if (seen.add(item.id)) item,
    ];
    final pastIds = <String>{};
    final adult = json['adult'];
    return DutyFreeTrip(
      birthYear: _birthYear(json['birthYear']),
      legacyAdult: adult is bool ? adult : null,
      travel: DutyFreeTravel.fromJson(json['travel']) ?? _legacyTravel(items),
      items: items,
      receiptKeys: {
        if (keys is List)
          for (final k in keys)
            if (k is String) k,
      },
      pastTrips: [
        if (rawPast is List)
          for (final e in rawPast)
            if (PastDutyFreeTrip.fromJson(e) case final past?)
              if (pastIds.add(past.id)) past,
      ],
    );
  }

  /// 1900년부터 9999년 사이의 정수만 받는다. 아니면 모름(null).
  static int? _birthYear(Object? value) =>
      value is int && value >= 1900 && value <= 9999 ? value : null;

  /// 여행 정보가 없던 예전 저장값에 산 물건이 있으면 그 물건으로 여행을 만든다: 가장 많이
  /// 쓴 원화가 아닌 통화의 나라(없으면 일본), 시작일은 가장 이른 구매일, 귀국일은 없음.
  static DutyFreeTravel? _legacyTravel(List<DutyFreeItem> items) {
    if (items.isEmpty) return null;
    final counts = <String, int>{};
    for (final i in items) {
      if (TravelCountry.byCurrency(i.currency) == null) continue;
      counts[i.currency] = (counts[i.currency] ?? 0) + 1;
    }
    final currency = counts.isEmpty
        ? null
        : counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    final country =
        (currency == null ? null : TravelCountry.byCurrency(currency)) ??
        TravelCountry.all.first;
    final first = items
        .map((i) => i.purchasedAt)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    return DutyFreeTravel(
      countries: [country.code],
      startedAt: DateTime(first.year, first.month, first.day),
    );
  }
}
