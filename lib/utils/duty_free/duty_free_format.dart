import 'package:intl/intl.dart';

import '../../models/duty_free/duty_free_codes.dart';
import '../../models/duty_free/duty_free_item.dart';
import '../../models/duty_free/duty_free_rules.dart';
import '../../models/duty_free/duty_free_travel.dart';

/// 면세 화면의 금액·날짜 글자.
abstract final class DutyFreeFormat {
  static final NumberFormat _whole = NumberFormat('#,##0', 'en_US');
  static final NumberFormat _cents = NumberFormat('#,##0.##', 'en_US');

  static const Map<String, String> _symbols = {
    'JPY': '¥',
    'USD': r'$',
    'EUR': '€',
    'KRW': '₩',
    'TWD': r'NT$',
    'THB': '฿',
  };

  static const List<String> _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

  static String symbol(String currency) => _symbols[currency] ?? '';

  /// 달러 반올림: `$1,234`.
  static String usd(double value) => '\$${_whole.format(value.round())}';

  /// 원 반올림: `₩12,345`.
  static String krw(double value) => '₩${_whole.format(value.round())}';

  /// 숫자만(소수 두 자리까지): `1,280`, `12.5`.
  static String number(double value) => _cents.format(value);

  /// 입력 칸에 채울 숫자: 반올림·쉼표 없이 `1234.567`, 정수면 `.0` 없이 `12800`.
  static String editable(double value) =>
      value == value.truncateToDouble() && value.abs() < 1e15
      ? value.toInt().toString()
      : value.toString();

  static final RegExp _grouped = RegExp(r'^\d{1,3}(,\d{3})+(\.\d+)?$');

  /// 입력 칸의 숫자를 읽는다. 쉼표는 3자리씩 끊은 천 단위(`1,280`)만 받고, `1,5`처럼 다른 쉼표나
  /// 숫자가 아닌 글자가 있으면 다른 값으로 바꾸지 않고 null을 돌려준다.
  static double? parseNumber(String text) {
    final t = text.trim();
    if (t.contains(',') && !_grouped.hasMatch(t)) return null;
    final value = double.tryParse(t.replaceAll(',', ''));
    return value != null && value.isFinite ? value : null;
  }

  /// 현지 금액: `¥38,000 JPY`.
  static String money(double amount, String currency) =>
      '${symbol(currency)}${number(amount)} $currency';

  /// `11/28`.
  static String monthDay(DateTime d) => '${d.month}/${d.day}';

  /// `11/28 (토)`.
  static String day(DateTime d) =>
      '${monthDay(d)} (${_weekdays[d.weekday - 1]})';

  /// `11월 27일 오전 9:00`.
  static String dateTime(DateTime d) {
    final am = d.hour < 12;
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '${d.month}월 ${d.day}일 ${am ? '오전' : '오후'} $h:$m';
  }

  static String isoDay(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// 담배 종류의 단위 코드: 규칙에 있으면 규칙의 단위, 없으면 앱이 아는 단위.
  static String? tobaccoUnit(String type, DutyFreeRules? rules) =>
      rules?.tobaccoLimits[type]?.unit ?? DutyFreeCodes.knownTobaccoUnit(type);

  /// 담배 양과 단위: `200개비`. 단위를 모르면 `200(단위 모름)`.
  static String tobaccoAmount(
    double amount,
    String type,
    DutyFreeRules? rules,
  ) {
    final unit = DutyFreeCodes.unitLabel(tobaccoUnit(type, rules));
    return '${number(amount)}${unit ?? '(단위 모름)'}';
  }

  /// 목록 줄의 수량·용량: ` · 3병 × 0.7L`, ` · 2갑 × 20개비`.
  ///
  /// 종류가 없는 예전 담배 기록은 그때 넣은 대로 ` · 2갑`이다.
  static String quantity(
    DutyFreeItem item, {
    DutyFreeRules? rules,
  }) => switch (item.category) {
    DutyFreeCategory.liquor => ' · ${item.quantity}병 × ${number(item.volume)}L',
    DutyFreeCategory.perfume =>
      ' · ${item.quantity}개 × ${number(item.volume)}mL',
    DutyFreeCategory.tobacco => _tobaccoQuantity(item, rules),
    DutyFreeCategory.general => item.quantity > 1 ? ' · ${item.quantity}개' : '',
  };

  static String _tobaccoQuantity(DutyFreeItem item, DutyFreeRules? rules) {
    final type = item.tobaccoType;
    if (type == null) return ' · ${item.quantity}갑';
    final words = DutyFreeCodes.tobaccoWords(type, tobaccoUnit(type, rules));
    final count = '${item.quantity}${words.countUnit}';
    return item.volume > 0
        ? ' · $count × ${tobaccoAmount(item.volume, type, rules)}'
        : ' · $count';
  }

  /// 여행 기간: `11/22 (일) ~ 11/30 (월)`.
  static String period(DateTime from, DateTime to) =>
      '${day(from)} ~ ${day(to)}';

  /// 지난 여행 요약 줄: `산 물건 4개 · 일반 물품 $310 · 주류 1.4L · 궐련 200개비`.
  ///
  /// 예전 앱이 남긴 요약([PastDutyFreeTrip.legacy])은 값을 그대로 보이고, 일반 물품 합계가
  /// 예시 환율로 계산한 값이라고 붙인다. 지금 앱의 요약에 일반 물품 합계가 없으면(환율이
  /// 없었거나 환산 못 한 물건이 있었음) 계산하지 않았다고 보인다.
  static String pastTrip(PastDutyFreeTrip trip, {DutyFreeRules? rules}) {
    final legacy = trip.legacy;
    final liters = trip.liquorLiters;
    final generalUsd = trip.generalUsd;
    return [
      '산 물건 ${trip.itemCount}개',
      if (generalUsd != null)
        '일반 물품 ${usd(generalUsd)}${legacy ? '(예전 예시 환율)' : ''}'
      else if (!legacy)
        '일반 물품 합계 미계산',
      if (liters != null && liters > 0)
        '주류 ${number(liters)}L'
      else if (trip.liquorBottles > 0)
        '주류 ${trip.liquorBottles}병',
      if (trip.liquorUnknownVolumeItems > 0)
        '용량 모르는 주류 ${trip.liquorUnknownVolumeItems}개',
      if (trip.tobaccoPacks > 0) '담배 ${trip.tobaccoPacks}갑',
      for (final e in trip.tobacco.entries)
        '${DutyFreeCodes.tobaccoLabel(e.key)} ${tobaccoAmount(e.value, e.key, rules)}',
      if (trip.tobaccoUnknownItems > 0)
        '종류 모르는 담배 ${trip.tobaccoUnknownItems}개',
      if (trip.perfumeMl > 0) '향수 ${number(trip.perfumeMl)}mL',
      if (trip.perfumeUnknownVolumeItems > 0)
        '용량 모르는 향수 ${trip.perfumeUnknownVolumeItems}개',
    ].join(' · ');
  }
}
