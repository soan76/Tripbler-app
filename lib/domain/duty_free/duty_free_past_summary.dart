import '../../models/duty_free/duty_free_item.dart';
import '../../models/duty_free/duty_free_rates.dart';
import '../../models/duty_free/duty_free_travel.dart';

/// 마칠 여행의 지난 여행 요약을 만든다(설계 11-7).
///
/// 판정이 아니라 산 것의 기록이라 규칙 없이 물건에서 직접 모은다. 규칙을 받지 못했어도
/// 담배 종류별 양과 모르는 담배 수, 용량을 모르는 주류·향수 수가 빠지지 않는다. 일반 물품 합계(달러)는 [rates]가 있고
/// 모든 일반 물품을 환산했을 때만 남긴다(빠진 금액을 모르는 합계라서). [rulesVersion]은 그때
/// 쓰던 규칙 판이고, 규칙이 없었으면 null이다.
///
/// 끝난 날은 귀국일과 [now]의 날짜 중 이른 날(귀국일 전에 마치면 오늘)이고, 시작일보다
/// 이르지 않다.
PastDutyFreeTrip summarizePastTrip({
  required String id,
  required DutyFreeTrip trip,
  required DutyFreeTravel travel,
  required String? rulesVersion,
  required DutyFreeRates? rates,
  required DateTime now,
}) {
  var generalUsd = 0.0;
  var generalComplete = true;
  var bottles = 0;
  var liters = 0.0;
  var liquorNoVolume = 0;
  var ml = 0.0;
  var perfumeNoVolume = 0;
  final tobacco = <String, double>{};
  var tobaccoUnknown = 0;
  for (final item in trip.items) {
    switch (item.category) {
      case DutyFreeCategory.general:
        final usd = rates?.toUsd(item.amount, item.currency);
        if (usd == null) {
          generalComplete = false;
        } else {
          generalUsd += usd;
        }
      case DutyFreeCategory.liquor:
        bottles += item.quantity;
        if (item.volume <= 0) {
          liquorNoVolume++;
        } else {
          liters += item.totalVolume;
        }
      case DutyFreeCategory.tobacco:
        final type = item.tobaccoType;
        if (type == null || item.volume <= 0) {
          tobaccoUnknown++;
        } else {
          tobacco[type] = (tobacco[type] ?? 0) + item.totalVolume;
        }
      case DutyFreeCategory.perfume:
        if (item.volume <= 0) {
          perfumeNoVolume++;
        } else {
          ml += item.totalVolume;
        }
    }
  }

  final today = DateTime(now.year, now.month, now.day);
  final returnDate = travel.returnDate;
  var to = returnDate != null && returnDate.isBefore(today)
      ? returnDate
      : today;
  if (to.isBefore(travel.startedAt)) to = travel.startedAt;

  return PastDutyFreeTrip(
    id: id,
    countries: travel.countries,
    from: travel.startedAt,
    to: to,
    itemCount: trip.items.length,
    generalUsd: generalComplete ? generalUsd : null,
    liquorBottles: bottles,
    liquorLiters: liters,
    tobacco: tobacco,
    tobaccoUnknownItems: tobaccoUnknown,
    liquorUnknownVolumeItems: liquorNoVolume,
    perfumeUnknownVolumeItems: perfumeNoVolume,
    perfumeMl: ml,
    rulesVersion: rulesVersion,
    summaryVersion: PastDutyFreeTrip.currentSummaryVersion,
  );
}
