import '../../models/duty_free/duty_free_codes.dart';
import '../../models/duty_free/duty_free_item.dart';
import '../../models/duty_free/duty_free_rates.dart';
import '../../models/duty_free/duty_free_rules.dart';
import 'duty_free_age.dart';
import 'duty_free_tax.dart';

export 'duty_free_age.dart' show AgeEligibility;
export 'duty_free_tax.dart' show TaxEstimate, TaxOutcome;

/// 한도·별도 기준 한 줄의 상태.
///
/// [unknown](판정 불가)은 "이내"가 아니다. 초과는 "모르는 값을 모두 0으로 놓아도 넘는가"로
/// 확정하므로, 확정 초과는 다른 물건이 판정 불가여도 [over]다(설계 11-6).
enum SeparateLimitStatus { none, within, over, unknown }

SeparateLimitStatus _status({
  required bool has,
  required bool over,
  required bool unknown,
}) => !has
    ? SeparateLimitStatus.none
    : over
    ? SeparateLimitStatus.over
    : unknown
    ? SeparateLimitStatus.unknown
    : SeparateLimitStatus.within;

/// 일반 물품 한도 계산 결과.
class GeneralLimitSummary {
  const GeneralLimitSummary({
    required this.spentUsd,
    required this.limitUsd,
    required this.unconvertible,
    this.domesticUnknown = 0,
  });

  /// 한도의 90% 이상이면 경고한다.
  static const double nearRatio = 0.9;

  /// 달러로 바꾼 물건의 합계. 환율이 없는 물건·한도에 넣는지 모르는 물건은 빠진다.
  final double spentUsd;
  final double limitUsd;

  /// 환율이 없어 합계에서 빠진 물건 수.
  final int unconvertible;

  /// 규칙이 국내(출국) 면세점 구매를 한도에 넣지 않는다고 해 합계에서 빠진 출국 면세점
  /// 물건 수(앱이 그 규칙을 계산하지 않아 판정 불가).
  final int domesticUnknown;

  /// 확정 초과(빠진 물건을 0으로 놓아도 넘음).
  bool get over => spentUsd > limitUsd;

  /// 초과는 아니지만 빠진 물건이 있어 이내인지 알 수 없다.
  bool get unknown => !over && (unconvertible > 0 || domesticUnknown > 0);
  double get remainingUsd => limitUsd - spentUsd;
  double get overUsd => over ? spentUsd - limitUsd : 0;
  double get ratio => limitUsd <= 0 ? 1 : spentUsd / limitUsd;
  bool get near => !over && !unknown && ratio >= nearRatio;
}

class LiquorSummary {
  const LiquorSummary({
    required this.bottles,
    required this.liters,
    required this.usd,
    required this.status,
    this.unconvertible = 0,
    this.unknownVolumeItems = 0,
    this.domesticUnknown = 0,
  });

  /// 판정에 넣은 병 수.
  final int bottles;

  /// 병당 용량을 아는 주류의 용량 합계(L).
  final double liters;

  /// 달러로 바꾼 금액. 환율이 없는 주류는 빠진다.
  final double usd;
  final SeparateLimitStatus status;

  /// 환율이 없어 [usd]에서 빠진 주류 수.
  final int unconvertible;

  /// 병당 용량을 몰라(0) [liters]에서 빠진 주류 수.
  final int unknownVolumeItems;

  /// 기준에 넣는지 몰라 모두 빠진 출국 면세점 주류 수.
  final int domesticUnknown;
}

class TobaccoSummary {
  const TobaccoSummary({
    required this.amounts,
    required this.unknownItems,
    required this.mixedTypes,
    required this.status,
    this.domesticUnknown = 0,
  });

  /// 담배 종류 코드 → 양 합계(그 종류 단위). 종류·개당 양을 아는 물건만.
  final Map<String, double> amounts;

  /// 종류나 개당 양을 몰라 판정하지 못한 물건 수.
  final int unknownItems;

  /// 한 종류만 면세인데 두 종류 이상을 샀는지.
  final bool mixedTypes;
  final SeparateLimitStatus status;

  /// 기준에 넣는지 몰라 빠진 출국 면세점 담배 수.
  final int domesticUnknown;
}

class PerfumeSummary {
  const PerfumeSummary({
    required this.ml,
    required this.status,
    this.unknownVolumeItems = 0,
    this.domesticUnknown = 0,
  });

  /// 개당 용량을 아는 향수의 용량 합계(mL).
  final double ml;
  final SeparateLimitStatus status;

  /// 개당 용량을 몰라(0) [ml]에서 빠진 향수 수.
  final int unknownVolumeItems;

  /// 기준에 넣는지 몰라 빠진 출국 면세점 향수 수.
  final int domesticUnknown;
}

/// 면세 화면 요약.
class DutyFreeSummary {
  const DutyFreeSummary({
    required this.general,
    required this.liquor,
    required this.tobacco,
    required this.perfume,
    required this.age,
    required this.tax,
  });

  final GeneralLimitSummary general;
  final LiquorSummary liquor;
  final TobaccoSummary tobacco;
  final PerfumeSummary perfume;
  final AgeEligibility age;

  /// 일반 물품 한도 확정 초과일 때만. 계산하지 못하면 이유를 담는다.
  final TaxOutcome? tax;

  bool get liquorOver => liquor.status == SeparateLimitStatus.over;
  bool get tobaccoOver => tobacco.status == SeparateLimitStatus.over;
  bool get perfumeOver => perfume.status == SeparateLimitStatus.over;
  bool get separateOver => liquorOver || tobaccoOver || perfumeOver;

  /// 확정 초과가 하나라도 있는지.
  bool get anyOver => general.over || separateOver;

  /// 판정 불가가 하나라도 있는지(확정 초과와 함께 있을 수 있다).
  bool get anyUnknown =>
      general.unknown ||
      liquor.status == SeparateLimitStatus.unknown ||
      tobacco.status == SeparateLimitStatus.unknown ||
      perfume.status == SeparateLimitStatus.unknown;

  /// 신고 안내에 보일 초과 항목 이름.
  List<String> get overReasons => [
    if (general.over) '일반 물품 한도 초과',
    if (liquorOver) '주류 기준 초과',
    if (tobaccoOver) '담배 기준 초과',
    if (perfumeOver) '향수 기준 초과',
  ];

  /// 판정하지 못한 항목 이름.
  List<String> get unknownReasons => [
    if (general.unknown) '일반 물품',
    if (liquor.status == SeparateLimitStatus.unknown) '주류',
    if (tobacco.status == SeparateLimitStatus.unknown) '담배',
    if (perfume.status == SeparateLimitStatus.unknown) '향수',
  ];
}

/// 산 물건·규칙·환율·나이로 일반 한도와 별도 기준을 나눠 계산한다.
///
/// 환율([rates])이 없으면 금액 판정은 판정 불가이고, 수량·용량 판정은 그대로 한다.
/// 개당 양을 모르는(0) 주류·향수·담배는 그 양 기준을 판정 불가로 둔다(설계 11-7).
/// 규칙이 국내 면세점 구매를 넣지 않는다는 기준(`includesDomesticDutyFreePurchases`
/// false)에 출국 면세점 물건이 있으면, 그 물건을 빼고 계산한 결과로 확정 초과만 보이고
/// 아니면 판정 불가다.
class DutyFreeCalculator {
  const DutyFreeCalculator();

  static bool _includesDomestic(DutyFreeRules rules, DutyFreeCategory c) =>
      switch (c) {
        DutyFreeCategory.general => rules.generalIncludesDomestic,
        DutyFreeCategory.liquor => rules.liquorIncludesDomestic,
        DutyFreeCategory.tobacco => rules.tobaccoIncludesDomestic,
        DutyFreeCategory.perfume => rules.perfumeIncludesDomestic,
      };

  DutyFreeSummary summarize({
    required List<DutyFreeItem> items,
    required DutyFreeRules rules,
    required DutyFreeRates? rates,
    required AgeEligibility age,
  }) {
    var spent = 0.0;
    var unconvertible = 0;
    var generalDomestic = 0;
    var hasLiquor = false;
    var bottles = 0;
    var liters = 0.0;
    var liquorUsd = 0.0;
    var liquorUnconvertible = 0;
    var liquorNoVolume = 0;
    var liquorDomestic = 0;
    final tobacco = <String, double>{};
    var tobaccoUnknown = 0;
    var tobaccoDomestic = 0;
    var hasTobacco = false;
    var ml = 0.0;
    var perfumeNoVolume = 0;
    var perfumeDomestic = 0;
    var hasPerfume = false;
    final general = <DutyFreeItem>[];
    for (final item in items) {
      // 앱이 계산하지 않는 규칙(국내 면세점 구매 제외)에 걸린 물건은 0으로 놓는다.
      final unjudged =
          item.place == PurchasePlace.departureDutyFree &&
          !_includesDomestic(rules, item.category);
      final usd = rates?.toUsd(item.amount, item.currency);
      switch (item.category) {
        case DutyFreeCategory.general:
          general.add(item);
          if (unjudged) {
            generalDomestic++;
          } else if (usd == null) {
            unconvertible++;
          } else {
            spent += usd;
          }
        case DutyFreeCategory.liquor:
          hasLiquor = true;
          if (unjudged) {
            liquorDomestic++;
          } else {
            bottles += item.quantity;
            if (item.volume <= 0) {
              liquorNoVolume++;
            } else {
              liters += item.totalVolume;
            }
            if (usd == null) {
              liquorUnconvertible++;
            } else {
              liquorUsd += usd;
            }
          }
        case DutyFreeCategory.tobacco:
          hasTobacco = true;
          final type = item.tobaccoType;
          if (unjudged) {
            tobaccoDomestic++;
          } else if (type == null || item.volume <= 0) {
            tobaccoUnknown++;
          } else {
            tobacco[type] = (tobacco[type] ?? 0) + item.totalVolume;
          }
        case DutyFreeCategory.perfume:
          hasPerfume = true;
          if (unjudged) {
            perfumeDomestic++;
          } else if (item.volume <= 0) {
            perfumeNoVolume++;
          } else {
            ml += item.totalVolume;
          }
      }
    }

    bool blockedByAge(String code) =>
        rules.ageApplies(code) && age == AgeEligibility.ineligible;
    bool ageUnknown(String code) => rules.ageApplies(code) && !age.known;

    final generalSummary = GeneralLimitSummary(
      spentUsd: spent,
      limitUsd: rules.generalLimitUsd,
      unconvertible: unconvertible,
      domesticUnknown: generalDomestic,
    );

    final maxBottles = rules.liquorMaxBottles;
    final liquorStatus = _status(
      has: hasLiquor,
      over:
          blockedByAge(DutyFreeCodes.liquor) ||
          liters > rules.liquorMaxLiters + 1e-9 ||
          liquorUsd > rules.liquorMaxUsd ||
          (maxBottles != null && bottles > maxBottles),
      unknown:
          liquorUnconvertible > 0 ||
          liquorNoVolume > 0 ||
          liquorDomestic > 0 ||
          ageUnknown(DutyFreeCodes.liquor),
    );

    // 앱이 모르는 종류(규칙에 없음·단위 모름)는 양을 알아도 판정하지 못한다.
    var tobaccoOver = blockedByAge(DutyFreeCodes.tobacco);
    var tobaccoUnjudged = tobaccoUnknown > 0 || tobaccoDomestic > 0;
    for (final e in tobacco.entries) {
      final limit = rules.tobaccoLimits[e.key];
      if (limit == null || !limit.unitKnown) {
        tobaccoUnjudged = true;
      } else if (e.value > limit.quantity + 1e-9) {
        tobaccoOver = true;
      }
    }
    final mixed = rules.tobaccoSingleTypeOnly && tobacco.length > 1;
    final tobaccoStatus = _status(
      has: hasTobacco,
      over: tobaccoOver || mixed,
      unknown: tobaccoUnjudged || ageUnknown(DutyFreeCodes.tobacco),
    );

    final perfumeStatus = _status(
      has: hasPerfume,
      over:
          blockedByAge(DutyFreeCodes.perfume) || ml > rules.perfumeMaxMl + 1e-9,
      unknown:
          perfumeNoVolume > 0 ||
          perfumeDomestic > 0 ||
          ageUnknown(DutyFreeCodes.perfume),
    );

    return DutyFreeSummary(
      general: generalSummary,
      liquor: LiquorSummary(
        bottles: bottles,
        liters: liters,
        usd: liquorUsd,
        unconvertible: liquorUnconvertible,
        unknownVolumeItems: liquorNoVolume,
        domesticUnknown: liquorDomestic,
        status: liquorStatus,
      ),
      tobacco: TobaccoSummary(
        amounts: Map.unmodifiable(tobacco),
        unknownItems: tobaccoUnknown,
        mixedTypes: mixed,
        domesticUnknown: tobaccoDomestic,
        status: tobaccoStatus,
      ),
      perfume: PerfumeSummary(
        ml: ml,
        unknownVolumeItems: perfumeNoVolume,
        domesticUnknown: perfumeDomestic,
        status: perfumeStatus,
      ),
      age: age,
      tax: !generalSummary.over
          ? null
          : generalDomestic > 0
          ? const TaxOutcome.blocked('출국 면세점 물건을 한도에 넣는지 확인하지 못해 세금을 계산하지 않아요')
          : estimateGeneralTax(
              overUsd: generalSummary.overUsd,
              generalItems: general,
              unconvertible: unconvertible,
              rules: rules,
              rates: rates,
            ),
    );
  }
}
