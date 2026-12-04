import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/duty_free/duty_free_age.dart';
import 'package:tripbler/domain/duty_free/duty_free_calculator.dart';
import 'package:tripbler/models/duty_free/duty_free_codes.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/models/duty_free/duty_free_rates.dart';
import 'package:tripbler/models/duty_free/duty_free_rules.dart';

import '../../helpers/duty_free_rules_fixture.dart';

DutyFreeItem _general(
  double usd, {
  String? category = DutyFreeCodes.generalTax,
  String id = 'a',
  String currency = 'USD',
}) => DutyFreeItem(
  id: id,
  category: DutyFreeCategory.general,
  name: '물건',
  quantity: 1,
  volume: 0,
  amount: usd,
  currency: currency,
  place: PurchasePlace.local,
  purchasedAt: DateTime(2026, 11, 28),
  taxCategory: category,
);

TaxOutcome? _tax(List<DutyFreeItem> items, {DutyFreeRates? rates}) =>
    const DutyFreeCalculator()
        .summarize(
          items: items,
          rules: sampleRules(),
          rates: rates ?? sampleRates(),
          age: AgeEligibility.eligible,
        )
        .tax;

void main() {
  group('세금', () {
    test('일반 15%: 초과 \$100 → ₩139,000 × 15%, 감면 30%', () {
      final tax = _tax([_general(900)])!.estimate!;
      expect(tax.overKrw, closeTo(139000, 1e-6));
      expect(tax.rate, 0.15);
      expect(tax.taxKrw, closeTo(20850, 1e-6));
      expect(tax.discountKrw, closeTo(6255, 1e-6));
      expect(tax.discountCapped, isFalse);
      expect(tax.totalKrw, closeTo(14595, 1e-6));
    });

    test('같은 단일 세율 품목만 있으면 그 세율로 계산한다', () {
      final tax = _tax([
        _general(500, category: 'LEATHER_TEXTILE_FOOTWEAR'),
        _general(500, category: 'LEATHER_TEXTILE_FOOTWEAR', id: 'b'),
      ])!.estimate!;
      expect(tax.rate, 0.18);
      expect(tax.category, 'LEATHER_TEXTILE_FOOTWEAR');
    });

    test('자진신고 감면은 20만원 상한', () {
      final tax = _tax([_general(10800)])!.estimate!;
      // 초과 $10,000 × 1,390 × 15% = ₩2,085,000, 30% = ₩625,500 → 상한 ₩200,000.
      expect(tax.discountKrw, 200000);
      expect(tax.discountCapped, isTrue);
    });

    test('세율 품목이 섞이면 계산하지 않는다', () {
      final t = _tax([
        _general(500),
        _general(500, category: 'FUR_PRODUCT', id: 'b'),
      ])!;
      expect(t.estimate, isNull);
      expect(t.blockedReason, contains('섞여'));
    });

    test('세율 품목을 모르는 물건이 있으면 계산하지 않는다', () {
      final t = _tax([_general(900, category: null)])!;
      expect(t.estimate, isNull);
      expect(t.blockedReason, contains('고르지 않은'));
    });

    test('기준가격 산식이 있는 품목은 하나뿐이어도 계산하지 않는다', () {
      final t = _tax([_general(900, category: 'LUXURY_WATCH_BAG')])!;
      expect(t.estimate, isNull);
      expect(t.blockedReason, contains('기준가격'));
    });

    test('일반 세율 제외 품목과 규칙에 없는 품목은 계산하지 않는다', () {
      expect(
        _tax([_general(900, category: 'HIGH_END_FUR')])!.blockedReason,
        contains('간이세율'),
      );
      expect(
        _tax([_general(900, category: 'NEW_CODE')])!.blockedReason,
        contains('규칙에 없는'),
      );
    });

    test('환율이 없는 물건이 있거나 원화 환율이 없으면 계산하지 않는다', () {
      expect(
        _tax([
          _general(900),
          _general(10, currency: 'VND', id: 'b'),
        ])!.blockedReason,
        contains('환율이 없는 물건'),
      );
      final noKrw = DutyFreeRates(
        usdPerUnit: const {'USD': 1},
        fetchedAt: DateTime(2026),
      );
      expect(
        _tax([_general(900)], rates: noKrw)!.blockedReason,
        contains('원화 환율'),
      );
    });
  });

  group('나이(출생 연도 기준)', () {
    final rules = sampleRules();
    AgeEligibility judge(
      int? birth, {
      DateTime? returnDate,
      int start = 2026,
    }) => judgeAge(
      rules: rules,
      birthYear: birth,
      travelStartedAt: DateTime(start, 11, 22),
      returnDate: returnDate,
    );

    test('입국한 해 − 출생 연도 = 19이면 자격, 18이면 없음', () {
      expect(
        judge(2007, returnDate: DateTime(2026, 11, 30)),
        AgeEligibility.eligible,
      );
      expect(
        judge(2008, returnDate: DateTime(2026, 11, 30)),
        AgeEligibility.ineligible,
      );
    });

    test('귀국일이 다음 해면 그 해로 판정한다', () {
      expect(
        judge(2008, returnDate: DateTime(2027, 1, 2)),
        AgeEligibility.eligible,
      );
    });

    test('귀국일이 없으면 시작 연도에 자격이 있을 때만 자격, 아니면 귀국일 필요', () {
      expect(judge(2007), AgeEligibility.eligible);
      expect(judge(2008), AgeEligibility.needsReturnDate);
    });

    test('출생 연도가 없으면 판정하지 않는다', () {
      expect(
        judge(null, returnDate: DateTime(2026, 11, 30)),
        AgeEligibility.needsBirthYear,
      );
    });

    test('앱이 모르는 나이 기준이면 판정하지 않는다', () {
      final map = sampleRulesMap();
      map['ageRestriction']['ageBasis'] = 'FULL_AGE';
      final other = DutyFreeRules.fromJson(map, receivedAt: DateTime(2026));
      expect(
        judgeAge(
          rules: other,
          birthYear: 1990,
          travelStartedAt: DateTime(2026),
          returnDate: DateTime(2026, 2),
        ),
        AgeEligibility.unsupportedBasis,
      );
    });
  });
}
