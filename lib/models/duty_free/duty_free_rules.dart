/// 입국 면세 규칙(서버 `GET /api/v1/duty-free/rules`, backend/docs/duty-free-rules-api.md).
///
/// 서버 계약을 그대로 옮긴다. 환율은 없다([DutyFreeRates]). 농축수산물·미신고 가산세는 앱이
/// 계산하지 않아 읽지 않는다. 담배 종류·단위·세율 품목·나이 적용 품목은 서버 코드 문자열로
/// 두며, 앱이 모르는 코드도 버리지 않는다(설계 11-5).
library;

import 'duty_free_codes.dart';

class DutyFreeRuleSource {
  const DutyFreeRuleSource({
    required this.id,
    required this.title,
    required this.url,
    required this.version,
    required this.checkedDate,
  });

  final String id;
  final String title;
  final String url;
  final String version;
  final DateTime checkedDate;
}

/// 담배 한 종류의 면세 수량. [unit]은 서버 단위 코드이고, 앱이 모르는 단위면
/// [unitKnown]이 false다(그 종류는 판정하지 못한다).
class TobaccoLimit {
  const TobaccoLimit({
    required this.type,
    required this.quantity,
    required this.unit,
  });

  final String type;
  final double quantity;
  final String unit;

  bool get unitKnown => DutyFreeCodes.unitLabel(unit) != null;
}

/// 품목별 간이세율. [thresholdKrw]가 있으면 과세가격이 그 값을 넘을 때
/// 세액 = [baseAmountKrw] + (과세가격 − [thresholdKrw]) × [rate]이다.
class CategoryRate {
  const CategoryRate({
    required this.code,
    required this.rate,
    this.baseAmountKrw,
    this.thresholdKrw,
  });

  final String code;
  final double rate;
  final double? baseAmountKrw;
  final double? thresholdKrw;
}

class DutyFreeRules {
  const DutyFreeRules({
    required this.country,
    required this.countryName,
    required this.rulesVersion,
    required this.checkedDate,
    required this.generalLimitUsd,
    required this.minimumAge,
    required this.ageBasis,
    required this.ageAppliesTo,
    required this.liquorMaxLiters,
    required this.liquorMaxUsd,
    required this.liquorMaxBottles,
    required this.tobaccoSingleTypeOnly,
    required this.tobaccoLimits,
    required this.perfumeMaxMl,
    required this.separateWholeItemTaxed,
    required this.selfReportRate,
    required this.selfReportMaxKrw,
    required this.generalTaxRate,
    required this.taxExcluded,
    required this.categoryRates,
    required this.sources,
    required this.receivedAt,
    this.generalIncludesDomestic = true,
    this.liquorIncludesDomestic = true,
    this.tobaccoIncludesDomestic = true,
    this.perfumeIncludesDomestic = true,
    this.stale = false,
  });

  /// 입국 국가 코드(`KR`)와 이름.
  final String country;
  final String countryName;
  final String rulesVersion;

  /// 법령 원문을 확인한 날.
  final DateTime checkedDate;
  final double generalLimitUsd;

  final int minimumAge;

  /// 나이 기준 코드. 앱은 `BIRTH_YEAR`만 계산하고, 다른 값이면 나이를 판정하지 않는다.
  final String ageBasis;

  /// 나이 기준을 적용하는 품목 코드(`LIQUOR`·`TOBACCO`). 모르는 코드도 남긴다.
  final Set<String> ageAppliesTo;

  final double liquorMaxLiters;
  final double liquorMaxUsd;

  /// 주류 병 수 기준. 없으면 null(병 수로 판정하지 않는다).
  final int? liquorMaxBottles;

  /// 둘 이상 종류를 가져오면 한 종류만 면세되는지.
  final bool tobaccoSingleTypeOnly;

  /// 담배 종류 코드 → 면세 수량. 서버 순서를 지킨다.
  final Map<String, TobaccoLimit> tobaccoLimits;
  final double perfumeMaxMl;

  /// 주류·담배·향수 중 하나라도 별도 기준을 넘으면 그 물품 가격 전체가 과세되는지.
  final bool separateWholeItemTaxed;

  final double selfReportRate;
  final double selfReportMaxKrw;
  final double generalTaxRate;

  /// 일반 세율에서 빠지는 품목 코드.
  final Set<String> taxExcluded;

  /// 품목 코드 → 품목별 간이세율.
  final Map<String, CategoryRate> categoryRates;
  final List<DutyFreeRuleSource> sources;

  /// 서버에서 받은 시각(저장값이면 그때 받은 시각).
  final DateTime receivedAt;

  /// 기준별 `includesDomesticDutyFreePurchases`: 국내(출국) 면세점에서 산 물건도 그 기준에
  /// 넣는지. 앱은 `true`만 계산하고, `false`인 기준에 출국 면세점 물건이 있으면 판정 불가다
  /// (빼고 계산하지 않는다, 설계 11-7).
  final bool generalIncludesDomestic;
  final bool liquorIncludesDomestic;
  final bool tobaccoIncludesDomestic;
  final bool perfumeIncludesDomestic;

  /// 새로 받지 못해 저장된 값을 쓰는지.
  final bool stale;

  bool ageApplies(String code) => ageAppliesTo.contains(code);

  /// 물건에 고를 담배 종류: 규칙에 있는 종류(서버 순서).
  List<String> get tobaccoTypes => tobaccoLimits.keys.toList();

  /// 물건에 고를 세율 품목: 일반 + 품목별 세율 + 일반 세율 제외 품목(주류·담배 제외).
  List<String> get taxCategories => [
    DutyFreeCodes.generalTax,
    ...categoryRates.keys,
    ...taxExcluded.where(
      (c) => c != DutyFreeCodes.liquor && c != DutyFreeCodes.tobacco,
    ),
  ];

  DutyFreeRules asStale() => DutyFreeRules(
    country: country,
    countryName: countryName,
    rulesVersion: rulesVersion,
    checkedDate: checkedDate,
    generalLimitUsd: generalLimitUsd,
    minimumAge: minimumAge,
    ageBasis: ageBasis,
    ageAppliesTo: ageAppliesTo,
    liquorMaxLiters: liquorMaxLiters,
    liquorMaxUsd: liquorMaxUsd,
    liquorMaxBottles: liquorMaxBottles,
    tobaccoSingleTypeOnly: tobaccoSingleTypeOnly,
    tobaccoLimits: tobaccoLimits,
    perfumeMaxMl: perfumeMaxMl,
    separateWholeItemTaxed: separateWholeItemTaxed,
    selfReportRate: selfReportRate,
    selfReportMaxKrw: selfReportMaxKrw,
    generalTaxRate: generalTaxRate,
    taxExcluded: taxExcluded,
    categoryRates: categoryRates,
    sources: sources,
    receivedAt: receivedAt,
    generalIncludesDomestic: generalIncludesDomestic,
    liquorIncludesDomestic: liquorIncludesDomestic,
    tobaccoIncludesDomestic: tobaccoIncludesDomestic,
    perfumeIncludesDomestic: perfumeIncludesDomestic,
    stale: true,
  );

  /// 서버 응답을 읽는다. 계산에 필요한 값이 빠지거나 형식이 틀리면 [FormatException]
  /// (일부만 맞는 규칙으로 계산하지 않는다). 모르는 코드는 버리지 않는다.
  static DutyFreeRules fromJson(
    Object? json, {
    required DateTime receivedAt,
    bool stale = false,
  }) {
    final root = _map(json, '응답');
    final basic = _map(root['basicAllowance'], 'basicAllowance');
    final age = _map(root['ageRestriction'], 'ageRestriction');
    final liquor = _map(root['liquor'], 'liquor');
    final tobacco = _map(root['tobacco'], 'tobacco');
    final perfume = _map(root['perfume'], 'perfume');
    final self = _map(root['selfReport'], 'selfReport');
    final tax = _map(root['simplifiedTaxRates'], 'simplifiedTaxRates');

    final limits = <String, TobaccoLimit>{};
    for (final e in _list(tobacco['types'], 'tobacco.types')) {
      final m = _map(e, 'tobacco.types[]');
      final type = _code(m['type'], 'tobacco.types[].type');
      if (limits.containsKey(type)) {
        throw FormatException('담배 종류가 중복되어 있습니다: $type');
      }
      limits[type] = TobaccoLimit(
        type: type,
        quantity: _positive(m['quantity'], 'tobacco.types[].quantity'),
        unit: _code(m['unit'], 'tobacco.types[].unit'),
      );
    }

    final rates = <String, CategoryRate>{};
    for (final e in _list(tax['categoryRates'], 'categoryRates')) {
      final m = _map(e, 'categoryRates[]');
      final code = _code(m['category'], 'categoryRates[].category');
      if (rates.containsKey(code)) {
        throw FormatException('세율 품목이 중복되어 있습니다: $code');
      }
      rates[code] = CategoryRate(
        code: code,
        rate: _rate(m['rate'], 'categoryRates[].rate'),
        baseAmountKrw: _optionalNonNegative(m['baseAmountKrw']),
        thresholdKrw: _optionalNonNegative(m['thresholdKrw']),
      );
    }

    final bottles = liquor['maxBottles'];
    if (bottles != null && (bottles is! int || bottles < 1)) {
      throw const FormatException('liquor.maxBottles 값이 올바르지 않습니다.');
    }

    return DutyFreeRules(
      country: _code(root['country'], 'country'),
      countryName: _text(root['countryName'], 'countryName'),
      rulesVersion: _text(root['rulesVersion'], 'rulesVersion'),
      checkedDate: _date(root['checkedDate'], 'checkedDate'),
      generalLimitUsd: _positive(basic['limitUsd'], 'basicAllowance.limitUsd'),
      minimumAge: _positive(age['minimumAge'], 'minimumAge').round(),
      ageBasis: _code(age['ageBasis'], 'ageBasis'),
      ageAppliesTo: {
        for (final c in _list(age['appliesTo'], 'appliesTo'))
          _code(c, 'appliesTo[]'),
      },
      liquorMaxLiters: _positive(liquor['maxTotalLiters'], 'maxTotalLiters'),
      liquorMaxUsd: _positive(liquor['maxTotalUsd'], 'maxTotalUsd'),
      liquorMaxBottles: bottles as int?,
      tobaccoSingleTypeOnly: _bool(tobacco['singleTypeOnly'], 'singleTypeOnly'),
      tobaccoLimits: limits,
      perfumeMaxMl: _positive(perfume['maxMilliliters'], 'maxMilliliters'),
      separateWholeItemTaxed:
          liquor['wholeItemTaxedWhenExceeded'] == true ||
          tobacco['wholeItemTaxedWhenExceeded'] == true ||
          perfume['wholeItemTaxedWhenExceeded'] == true,
      selfReportRate: _rate(self['reductionRate'], 'reductionRate'),
      selfReportMaxKrw: _positive(self['maxReductionKrw'], 'maxReductionKrw'),
      generalTaxRate: _rate(tax['generalRate'], 'generalRate'),
      taxExcluded: {
        for (final c in _list(
          tax['generalRateExcludedCategories'],
          'generalRateExcludedCategories',
        ))
          _code(c, 'generalRateExcludedCategories[]'),
      },
      categoryRates: rates,
      sources: [
        for (final e in _list(root['sources'], 'sources'))
          _source(_map(e, 'sources[]')),
      ],
      receivedAt: receivedAt,
      generalIncludesDomestic: _domestic(basic, 'basicAllowance'),
      liquorIncludesDomestic: _domestic(liquor, 'liquor'),
      tobaccoIncludesDomestic: _domestic(tobacco, 'tobacco'),
      perfumeIncludesDomestic: _domestic(perfume, 'perfume'),
      stale: stale,
    );
  }

  /// 서버 검사기가 항상 보내는 값이라 빠지거나 bool이 아니면 [FormatException].
  static bool _domestic(Map<Object?, Object?> m, String name) => _bool(
    m['includesDomesticDutyFreePurchases'],
    '$name.includesDomesticDutyFreePurchases',
  );

  static DutyFreeRuleSource _source(Map<Object?, Object?> m) =>
      DutyFreeRuleSource(
        id: _text(m['id'], 'sources[].id'),
        title: _text(m['title'], 'sources[].title'),
        url: _text(m['url'], 'sources[].url'),
        version: _text(m['version'], 'sources[].version'),
        checkedDate: _date(m['checkedDate'], 'sources[].checkedDate'),
      );

  static Map<Object?, Object?> _map(Object? v, String name) =>
      v is Map ? v : throw FormatException('$name 값이 올바르지 않습니다.');

  static List<Object?> _list(Object? v, String name) =>
      v is List ? v : throw FormatException('$name 값이 올바르지 않습니다.');

  static String _text(Object? v, String name) => v is String && v.isNotEmpty
      ? v
      : throw FormatException('$name 값이 올바르지 않습니다.');

  /// 코드 문자열. 앱이 모르는 값이어도 받는다.
  static String _code(Object? v, String name) =>
      v is String && v.trim().isNotEmpty
      ? v.trim()
      : throw FormatException('$name 값이 올바르지 않습니다.');

  static bool _bool(Object? v, String name) =>
      v is bool ? v : throw FormatException('$name 값이 올바르지 않습니다.');

  static double _positive(Object? v, String name) =>
      v is num && v.isFinite && v > 0
      ? v.toDouble()
      : throw FormatException('$name 값이 올바르지 않습니다.');

  static double _rate(Object? v, String name) =>
      v is num && v.isFinite && v >= 0 && v <= 1
      ? v.toDouble()
      : throw FormatException('$name 값이 올바르지 않습니다.');

  static double? _optionalNonNegative(Object? v) {
    if (v == null) return null;
    if (v is num && v.isFinite && v >= 0) return v.toDouble();
    throw const FormatException('세율 기준 금액이 올바르지 않습니다.');
  }

  static DateTime _date(Object? v, String name) {
    final parsed = v is String ? DateTime.tryParse(v) : null;
    return parsed ?? (throw FormatException('$name 값이 올바르지 않습니다.'));
  }
}
