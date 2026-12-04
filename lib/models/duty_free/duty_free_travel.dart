/// 면세 화면의 여행(docs/mockups/duty-free.md 2절): 여행 나라·귀국일과 지난 여행 요약.
library;

/// 고를 수 있는 여행 나라. 현지 통화 환산과 물건 입력의 기본 통화에 쓴다.
class TravelCountry {
  const TravelCountry(this.code, this.name, this.currency);

  final String code;
  final String name;

  /// 그 나라의 통화(산 물건 통화 목록에 있는 코드).
  final String currency;

  static const List<TravelCountry> all = [
    TravelCountry('JP', '일본', 'JPY'),
    TravelCountry('TW', '대만', 'TWD'),
    TravelCountry('TH', '태국', 'THB'),
    TravelCountry('US', '미국', 'USD'),
    TravelCountry('FR', '프랑스', 'EUR'),
  ];

  static TravelCountry? byCode(Object? code) =>
      all.where((c) => c.code == code).firstOrNull;

  static TravelCountry? byCurrency(String currency) =>
      all.where((c) => c.currency == currency).firstOrNull;

  /// 나라 이름을 "·"로 잇는다. 예: "일본·대만".
  static String names(Iterable<String> codes) =>
      codes.map((c) => byCode(c)?.name ?? c).join('·');
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime? _readDay(Object? value) {
  final parsed = value is String ? DateTime.tryParse(value) : null;
  return parsed == null ? null : _day(parsed);
}

List<String>? _readCountries(Object? value) {
  if (value is! List) return null;
  final codes = <String>[];
  for (final c in value) {
    if (TravelCountry.byCode(c) != null && !codes.contains(c)) {
      codes.add(c as String);
    }
  }
  return codes.isEmpty ? null : codes;
}

/// 지금 여행. 나라는 하나 이상이고 처음 나라가 기본(통화)이다.
class DutyFreeTravel {
  const DutyFreeTravel({
    required this.countries,
    required this.startedAt,
    this.returnDate,
    this.returnFromSchedule = false,
    this.endAskedOn,
  });

  /// 나라 코드([TravelCountry.code]). 처음 나라가 기본이다.
  final List<String> countries;

  /// 여행을 시작한 날.
  final DateTime startedAt;

  /// 귀국일(날짜만). 정하지 않았으면 null.
  final DateTime? returnDate;

  /// 귀국일을 일정의 귀국 일정에서 가져오는지. false면 직접 고른 날짜다.
  final bool returnFromSchedule;

  /// "아직 여행 중"을 누른 날. 그다음 날부터 다시 묻는다.
  final DateTime? endAskedOn;

  TravelCountry get primary =>
      TravelCountry.byCode(countries.first) ?? TravelCountry.all.first;

  String get name => TravelCountry.names(countries);

  /// "여행을 마쳤나요?"를 물을지: 귀국일 다음 날부터, 오늘 미루지 않았으면.
  bool isEndDue(DateTime now) {
    final returnDate = this.returnDate;
    if (returnDate == null) return false;
    final today = _day(now);
    final asked = endAskedOn;
    return today.isAfter(returnDate) && (asked == null || today.isAfter(asked));
  }

  DutyFreeTravel copyWith({
    List<String>? countries,
    DateTime? returnDate,
    bool clearReturnDate = false,
    bool? returnFromSchedule,
    DateTime? endAskedOn,
    bool clearEndAskedOn = false,
  }) {
    return DutyFreeTravel(
      countries: countries ?? this.countries,
      startedAt: startedAt,
      returnDate: clearReturnDate
          ? null
          : (returnDate == null ? this.returnDate : _day(returnDate)),
      returnFromSchedule: returnFromSchedule ?? this.returnFromSchedule,
      endAskedOn: clearEndAskedOn
          ? null
          : (endAskedOn == null ? this.endAskedOn : _day(endAskedOn)),
    );
  }

  Map<String, Object?> toJson() => {
    'countries': countries,
    'startedAt': startedAt.toIso8601String(),
    if (returnDate != null) 'returnDate': returnDate!.toIso8601String(),
    if (returnFromSchedule) 'returnFromSchedule': true,
    if (endAskedOn != null) 'endAskedOn': endAskedOn!.toIso8601String(),
  };

  /// 형식이 틀리면 null. 모르는 나라 코드는 버리고, 남는 나라가 없으면 null.
  static DutyFreeTravel? fromJson(Object? json) {
    if (json is! Map) return null;
    final countries = _readCountries(json['countries']);
    final startedAt = _readDay(json['startedAt']);
    if (countries == null || startedAt == null) return null;
    return DutyFreeTravel(
      countries: countries,
      startedAt: startedAt,
      returnDate: _readDay(json['returnDate']),
      returnFromSchedule: json['returnFromSchedule'] == true,
      endAskedOn: _readDay(json['endAskedOn']),
    );
  }
}

/// 마친 여행의 요약. 물건 목록과 영수증 기록은 남기지 않는다.
///
/// [summaryVersion]과 [rulesVersion]이 모두 없으면 예전(예시 기준·예시 환율) 앱이 남긴
/// 요약이다([legacy]). 물건이 없어 다시 계산할 수 없으므로 값은 그대로 두고 화면에서 그렇다고
/// 알린다. 지금 앱은 규칙을 받지 못했어도 [summaryVersion]을 남긴다.
class PastDutyFreeTrip {
  const PastDutyFreeTrip({
    required this.id,
    required this.countries,
    required this.from,
    required this.to,
    required this.itemCount,
    required this.generalUsd,
    this.liquorBottles = 0,
    this.tobaccoPacks = 0,
    this.perfumeMl = 0,
    this.liquorLiters,
    this.tobacco = const {},
    this.tobaccoUnknownItems = 0,
    this.liquorUnknownVolumeItems = 0,
    this.perfumeUnknownVolumeItems = 0,
    this.rulesVersion,
    this.summaryVersion,
  });

  /// 지금 앱이 남기는 요약 판.
  static const int currentSummaryVersion = 2;

  final String id;
  final List<String> countries;
  final DateTime from;
  final DateTime to;
  final int itemCount;

  /// 일반 물품 합계(달러). 마칠 때 환율이 없었거나 환산 못 한 물건이 있었으면 null.
  final double? generalUsd;
  final int liquorBottles;

  /// 예전 요약의 담배 갑 수. 새 요약은 0이고 [tobacco]를 쓴다.
  final int tobaccoPacks;
  final double perfumeMl;

  /// 주류 용량 합계(L). 예전 요약은 null.
  final double? liquorLiters;

  /// 담배 종류 코드 → 양 합계(그 종류 단위). 종류·갑당 양을 아는 물건만 더한다.
  final Map<String, double> tobacco;

  /// 종류나 갑당 양을 몰라 [tobacco]에 넣지 못한 담배 물건 수.
  final int tobaccoUnknownItems;

  /// 병당 용량을 몰라 [liquorLiters]에 더하지 못한 주류 물건 수. 예전 요약은 0.
  final int liquorUnknownVolumeItems;

  /// 개당 용량을 몰라 [perfumeMl]에 더하지 못한 향수 물건 수. 예전 요약은 0.
  final int perfumeUnknownVolumeItems;

  /// 요약을 계산한 면세 규칙 판. 예전 요약이나 규칙 없이 마친 요약은 null.
  final String? rulesVersion;

  /// 요약 형식 판([currentSummaryVersion]). 예전 요약은 null.
  final int? summaryVersion;

  /// 예전(예시 기준·예시 환율) 앱이 남긴 요약인지.
  bool get legacy => summaryVersion == null && rulesVersion == null;

  String get name => TravelCountry.names(countries);

  Map<String, Object?> toJson() => {
    'id': id,
    'countries': countries,
    'from': from.toIso8601String(),
    'to': to.toIso8601String(),
    'itemCount': itemCount,
    if (generalUsd != null) 'generalUsd': generalUsd,
    'liquorBottles': liquorBottles,
    'tobaccoPacks': tobaccoPacks,
    'perfumeMl': perfumeMl,
    'liquorLiters': ?liquorLiters,
    if (tobacco.isNotEmpty) 'tobacco': tobacco,
    if (tobaccoUnknownItems > 0) 'tobaccoUnknownItems': tobaccoUnknownItems,
    if (liquorUnknownVolumeItems > 0)
      'liquorUnknownVolumeItems': liquorUnknownVolumeItems,
    if (perfumeUnknownVolumeItems > 0)
      'perfumeUnknownVolumeItems': perfumeUnknownVolumeItems,
    'rulesVersion': ?rulesVersion,
    'summaryVersion': ?summaryVersion,
  };

  static PastDutyFreeTrip? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final countries = _readCountries(json['countries']);
    final from = _readDay(json['from']);
    final to = _readDay(json['to']);
    final count = json['itemCount'];
    final usd = json['generalUsd'];
    int count0(Object? v) => v is int && v >= 0 ? v : 0;
    final ml = json['perfumeMl'];
    final liters = json['liquorLiters'];
    final rawTobacco = json['tobacco'];
    final version = json['rulesVersion'];
    final summaryVersion = json['summaryVersion'];
    if (id is! String ||
        id.isEmpty ||
        countries == null ||
        from == null ||
        to == null ||
        count is! int ||
        count < 0 ||
        (usd != null && (usd is! num || usd < 0))) {
      return null;
    }
    return PastDutyFreeTrip(
      id: id,
      countries: countries,
      from: from,
      to: to,
      itemCount: count,
      generalUsd: (usd as num?)?.toDouble(),
      liquorBottles: count0(json['liquorBottles']),
      tobaccoPacks: count0(json['tobaccoPacks']),
      perfumeMl: ml is num && ml >= 0 ? ml.toDouble() : 0,
      liquorLiters: liters is num && liters >= 0 ? liters.toDouble() : null,
      tobacco: {
        if (rawTobacco is Map)
          for (final e in rawTobacco.entries)
            if (e.key is String && e.value is num && (e.value as num) >= 0)
              e.key as String: (e.value as num).toDouble(),
      },
      tobaccoUnknownItems: count0(json['tobaccoUnknownItems']),
      liquorUnknownVolumeItems: count0(json['liquorUnknownVolumeItems']),
      perfumeUnknownVolumeItems: count0(json['perfumeUnknownVolumeItems']),
      rulesVersion: version is String && version.isNotEmpty ? version : null,
      summaryVersion: summaryVersion is int && summaryVersion > 0
          ? summaryVersion
          : null,
    );
  }
}
