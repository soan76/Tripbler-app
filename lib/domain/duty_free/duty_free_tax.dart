import 'dart:math' as math;

import '../../models/duty_free/duty_free_codes.dart';
import '../../models/duty_free/duty_free_item.dart';
import '../../models/duty_free/duty_free_rates.dart';
import '../../models/duty_free/duty_free_rules.dart';

/// 일반 물품 초과분의 예상 세금(간이세율, 자진신고 감면 상한 포함).
class TaxEstimate {
  const TaxEstimate({
    required this.overUsd,
    required this.overKrw,
    required this.category,
    required this.rate,
    required this.taxKrw,
    required this.discountRate,
    required this.discountKrw,
    required this.discountCapped,
  });

  final double overUsd;
  final double overKrw;

  /// 계산에 쓴 세율 품목 코드.
  final String category;
  final double rate;
  final double taxKrw;
  final double discountRate;
  final double discountKrw;

  /// 감면이 상한에 걸렸는지.
  final bool discountCapped;

  double get totalKrw => taxKrw - discountKrw;
}

/// 예상 세금 또는 계산하지 못한 이유.
class TaxOutcome {
  const TaxOutcome.estimated(TaxEstimate this.estimate) : blockedReason = null;

  const TaxOutcome.blocked(String this.blockedReason) : estimate = null;

  final TaxEstimate? estimate;

  /// 계산하지 못한 이유(화면 글자).
  final String? blockedReason;
}

/// 일반 물품 한도 초과분의 세금을 근거가 명확할 때만 계산한다(설계 11-3).
///
/// 일반 물품이 모두 같은 세율 품목이고, 그 품목이 일반 세율 제외 품목이 아니며 기준가격
/// 산식이 없는 단일 비율일 때만 계산한다. 이때는 면세 공제를 어느 물건에서 빼든 세액이 같다.
/// 품목이 섞이거나 모르거나, 환율이 없으면 계산하지 않고 이유를 돌려준다.
TaxOutcome estimateGeneralTax({
  required double overUsd,
  required List<DutyFreeItem> generalItems,
  required int unconvertible,
  required DutyFreeRules rules,
  required DutyFreeRates? rates,
}) {
  final krwPerUsd = rates?.krwPerUsd;
  if (krwPerUsd == null) {
    return const TaxOutcome.blocked('원화 환율이 없어 세금을 계산하지 않아요');
  }
  if (unconvertible > 0) {
    return const TaxOutcome.blocked('환율이 없는 물건이 있어 세금을 계산하지 않아요');
  }
  final categories = {for (final i in generalItems) i.taxCategory};
  if (categories.contains(null)) {
    return const TaxOutcome.blocked('세율 품목을 고르지 않은 물건이 있어 세금을 계산하지 않아요');
  }
  if (categories.length != 1) {
    return const TaxOutcome.blocked(
      '세율 품목이 섞여 있어 세금을 계산하지 않아요. 면세 금액을 어느 물건에서 빼는지 확인하지 못했어요',
    );
  }
  final category = categories.single!;
  if (rules.taxExcluded.contains(category)) {
    return const TaxOutcome.blocked('간이세율을 쓰지 않는 품목이라 세금을 계산하지 않아요');
  }
  final double rate;
  if (category == DutyFreeCodes.generalTax) {
    rate = rules.generalTaxRate;
  } else {
    final categoryRate = rules.categoryRates[category];
    if (categoryRate == null) {
      return const TaxOutcome.blocked('규칙에 없는 세율 품목이라 세금을 계산하지 않아요');
    }
    if (categoryRate.thresholdKrw != null) {
      return const TaxOutcome.blocked('기준가격에 따라 세율이 달라지는 품목이라 세금을 계산하지 않아요');
    }
    rate = categoryRate.rate;
  }
  final overKrw = overUsd * krwPerUsd;
  final tax = overKrw * rate;
  final rawDiscount = tax * rules.selfReportRate;
  final discount = math.min(rawDiscount, rules.selfReportMaxKrw);
  return TaxOutcome.estimated(
    TaxEstimate(
      overUsd: overUsd,
      overKrw: overKrw,
      category: category,
      rate: rate,
      taxKrw: tax,
      discountRate: rules.selfReportRate,
      discountKrw: discount,
      discountCapped: rawDiscount > rules.selfReportMaxKrw,
    ),
  );
}
