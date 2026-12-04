import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/duty_free/duty_free_calculator.dart';
import 'package:tripbler/models/duty_free/duty_free_codes.dart';
import 'package:tripbler/models/duty_free/duty_free_item.dart';
import 'package:tripbler/models/duty_free/duty_free_rates.dart';
import 'package:tripbler/models/duty_free/duty_free_rules.dart';

import '../../helpers/duty_free_rules_fixture.dart';

final _rules = sampleRules();
final _rates = sampleRates();

DutyFreeItem _item(
  DutyFreeCategory category,
  double amount, {
  String currency = 'USD',
  int quantity = 1,
  double volume = 0,
  String id = 'a',
  String? tobaccoType,
  String? taxCategory = DutyFreeCodes.generalTax,
  PurchasePlace place = PurchasePlace.local,
}) => DutyFreeItem(
  id: id,
  category: category,
  name: '물건',
  quantity: quantity,
  volume: volume,
  amount: amount,
  currency: currency,
  place: place,
  purchasedAt: DateTime(2026, 11, 28),
  tobaccoType: category == DutyFreeCategory.tobacco ? tobaccoType : null,
  taxCategory: category == DutyFreeCategory.general ? taxCategory : null,
);

DutyFreeItem _cig(int packs, {int perPack = 20, String id = 't'}) => _item(
  DutyFreeCategory.tobacco,
  50,
  quantity: packs,
  volume: perPack.toDouble(),
  tobaccoType: DutyFreeCodes.cigarette,
  id: id,
);

DutyFreeSummary _sum(
  List<DutyFreeItem> items, {
  AgeEligibility age = AgeEligibility.eligible,
  DutyFreeRates? rates,
  bool noRates = false,
  DutyFreeRules? rules,
}) => const DutyFreeCalculator().summarize(
  items: items,
  rules: rules ?? _rules,
  rates: noRates ? null : (rates ?? _rates),
  age: age,
);

void main() {
  test('구매가 없으면 한도가 그대로 남고 별도 기준은 모두 없음', () {
    final s = _sum([]);
    expect(s.general.remainingUsd, 800);
    expect(s.general.over, isFalse);
    expect(s.general.unknown, isFalse);
    expect(s.liquor.status, SeparateLimitStatus.none);
    expect(s.tobacco.status, SeparateLimitStatus.none);
    expect(s.perfume.status, SeparateLimitStatus.none);
    expect(s.anyOver, isFalse);
    expect(s.anyUnknown, isFalse);
    expect(s.tax, isNull);
  });

  test('일반 물품만 한도에 더하고, 통화는 환율로 달러로 바꾼다', () {
    final s = _sum([
      _item(DutyFreeCategory.general, 38000, currency: 'JPY'),
      _item(DutyFreeCategory.general, 120),
      _item(DutyFreeCategory.liquor, 300, volume: 0.7),
    ]);
    expect(s.general.spentUsd, closeTo(38000 * 0.0067 + 120, 1e-6));
    expect(s.liquor.status, SeparateLimitStatus.within);
  });

  group('주류(병 수 기준 없음)', () {
    test('작은 병 3개(합계 1.5L)는 이내', () {
      final s = _sum([
        _item(DutyFreeCategory.liquor, 90, quantity: 3, volume: 0.5),
      ]);
      expect(s.liquor.bottles, 3);
      expect(s.liquor.status, SeparateLimitStatus.within);
    });

    test('2L는 이내, 2.1L는 초과, \$400 넘으면 초과', () {
      expect(
        _sum([
          _item(DutyFreeCategory.liquor, 100, quantity: 2, volume: 1),
        ]).liquor.status,
        SeparateLimitStatus.within,
      );
      expect(
        _sum([
          _item(DutyFreeCategory.liquor, 100, quantity: 3, volume: 0.7),
        ]).liquorOver,
        isTrue,
      );
      expect(
        _sum([_item(DutyFreeCategory.liquor, 401, volume: 0.7)]).liquorOver,
        isTrue,
      );
    });

    test('환율이 없는 주류가 있으면 판정 불가, 용량이 넘으면 그래도 초과', () {
      final unknown = _sum([
        _item(DutyFreeCategory.liquor, 50, volume: 0.7),
        _item(DutyFreeCategory.liquor, 9000, currency: 'VND', volume: 0.7),
      ]);
      expect(unknown.liquor.unconvertible, 1);
      expect(unknown.liquor.status, SeparateLimitStatus.unknown);
      final over = _sum([
        _item(DutyFreeCategory.liquor, 9000, currency: 'VND', volume: 2.5),
      ]);
      expect(over.liquor.status, SeparateLimitStatus.over);
    });
  });

  group('담배(종류별 기준)', () {
    test('궐련 200개비는 이내, 201개비는 초과', () {
      expect(_sum([_cig(10)]).tobacco.status, SeparateLimitStatus.within);
      expect(
        _sum([_cig(10), _cig(1, perPack: 1, id: 'u')]).tobaccoOver,
        isTrue,
      );
    });

    test('두 종류 이상이면 한 종류만 면세라 초과', () {
      final s = _sum([
        _cig(1),
        _item(
          DutyFreeCategory.tobacco,
          30,
          volume: 20,
          tobaccoType: DutyFreeCodes.heatedTobacco,
          id: 'h',
        ),
      ]);
      expect(s.tobacco.mixedTypes, isTrue);
      expect(s.tobaccoOver, isTrue);
    });

    test('종류나 갑당 양을 모르면 판정 불가', () {
      final noType = _sum([_item(DutyFreeCategory.tobacco, 50, quantity: 2)]);
      expect(noType.tobacco.unknownItems, 1);
      expect(noType.tobacco.status, SeparateLimitStatus.unknown);
      expect(noType.anyOver, isFalse);
      expect(noType.unknownReasons, ['담배']);
    });

    test('확정 초과는 다른 담배가 판정 불가여도 유지한다', () {
      final s = _sum([
        _cig(11),
        _item(DutyFreeCategory.tobacco, 50, id: 'old'),
      ]);
      expect(s.tobacco.status, SeparateLimitStatus.over);
    });

    test('규칙에 없는 종류 코드는 양을 알아도 판정 불가(코드는 잃지 않음)', () {
      final s = _sum([
        _item(DutyFreeCategory.tobacco, 10, volume: 5, tobaccoType: 'NEW_KIND'),
      ]);
      expect(s.tobacco.amounts, {'NEW_KIND': 5});
      expect(s.tobacco.status, SeparateLimitStatus.unknown);
    });

    test('단위를 모르는 규칙 종류는 판정 불가', () {
      final map = sampleRulesMap();
      (map['tobacco']['types'] as List).add({
        'type': 'SNUS',
        'quantity': 100,
        'unit': 'POUCH',
      });
      final rules = DutyFreeRules.fromJson(map, receivedAt: DateTime(2026));
      expect(rules.tobaccoLimits['SNUS']!.unitKnown, isFalse);
      final s = _sum([
        _item(DutyFreeCategory.tobacco, 10, volume: 1, tobaccoType: 'SNUS'),
      ], rules: rules);
      expect(s.tobacco.status, SeparateLimitStatus.unknown);
    });
  });

  group('나이', () {
    test('나이 기준 미달이면 주류·담배는 있으면 초과, 향수는 용량으로만', () {
      final s = _sum([
        _item(DutyFreeCategory.liquor, 10, volume: 0.3),
        _cig(1, id: 'b'),
        _item(DutyFreeCategory.perfume, 50, volume: 50, id: 'c'),
      ], age: AgeEligibility.ineligible);
      expect(s.liquorOver, isTrue);
      expect(s.tobaccoOver, isTrue);
      expect(s.perfume.status, SeparateLimitStatus.within);
      expect(s.overReasons, ['주류 기준 초과', '담배 기준 초과']);
    });

    for (final age in [
      AgeEligibility.needsBirthYear,
      AgeEligibility.needsReturnDate,
      AgeEligibility.unsupportedBasis,
    ]) {
      test('나이를 모르면($age) 주류·담배는 판정 불가, 이내로 보지 않는다', () {
        final s = _sum([
          _item(DutyFreeCategory.liquor, 10, volume: 0.3),
          _cig(1, id: 'b'),
          _item(DutyFreeCategory.perfume, 50, volume: 50, id: 'c'),
        ], age: age);
        expect(s.liquor.status, SeparateLimitStatus.unknown);
        expect(s.tobacco.status, SeparateLimitStatus.unknown);
        expect(s.perfume.status, SeparateLimitStatus.within);
        expect(s.anyOver, isFalse);
        expect(s.anyUnknown, isTrue);
      });
    }

    test('나이를 몰라도 용량이 넘은 주류는 초과로 남는다', () {
      final s = _sum([
        _item(DutyFreeCategory.liquor, 10, quantity: 3, volume: 1),
      ], age: AgeEligibility.needsBirthYear);
      expect(s.liquor.status, SeparateLimitStatus.over);
    });
  });

  test('향수 mL 기준', () {
    final s = _sum([
      _item(DutyFreeCategory.perfume, 89, quantity: 3, volume: 50),
    ]);
    expect(s.perfume.ml, 150);
    expect(s.perfumeOver, isTrue);
  });

  group('일반 물품 판정 불가', () {
    test('환율이 없는 물건이 있으면 이내가 아니라 판정 불가', () {
      final s = _sum([
        _item(DutyFreeCategory.general, 100),
        _item(DutyFreeCategory.general, 100, currency: 'VND', id: 'b'),
      ]);
      expect(s.general.unconvertible, 1);
      expect(s.general.over, isFalse);
      expect(s.general.unknown, isTrue);
      expect(s.general.near, isFalse);
      expect(s.anyUnknown, isTrue);
    });

    test('환율이 없어도 환산한 것만으로 넘으면 확정 초과', () {
      final s = _sum([
        _item(DutyFreeCategory.general, 900),
        _item(DutyFreeCategory.general, 100, currency: 'VND', id: 'b'),
      ]);
      expect(s.general.over, isTrue);
      expect(s.general.unknown, isFalse);
    });

    test('환율 전체가 없으면 일반·주류 금액은 판정 불가, 용량·수량은 판정', () {
      final s = _sum([
        _item(DutyFreeCategory.general, 100),
        _item(DutyFreeCategory.liquor, 100, volume: 0.7, id: 'l'),
        _cig(1, id: 't'),
      ], noRates: true);
      expect(s.general.unknown, isTrue);
      expect(s.liquor.status, SeparateLimitStatus.unknown);
      expect(s.tobacco.status, SeparateLimitStatus.within);
    });
  });

  test('90% 이상이면 근접', () {
    expect(_sum([_item(DutyFreeCategory.general, 720)]).general.near, isTrue);
    expect(_sum([_item(DutyFreeCategory.general, 719)]).general.near, isFalse);
  });

  group('개당 용량을 모르는(0) 주류·향수', () {
    test('주류는 이내가 아니라 판정 불가, 금액은 계속 더한다', () {
      final s = _sum([
        _item(DutyFreeCategory.liquor, 50, volume: 0.7),
        _item(DutyFreeCategory.liquor, 30, id: 'w'),
      ]);
      expect(s.liquor.liters, closeTo(0.7, 1e-9));
      expect(s.liquor.bottles, 2);
      expect(s.liquor.usd, 80);
      expect(s.liquor.unknownVolumeItems, 1);
      expect(s.liquor.status, SeparateLimitStatus.unknown);
      expect(s.unknownReasons, contains('주류'));
    });

    test('주류 확정 초과(용량·금액·나이)는 용량 모르는 병이 있어도 유지', () {
      final noVolume = _item(DutyFreeCategory.liquor, 30, id: 'w');
      expect(
        _sum([
          noVolume,
          _item(DutyFreeCategory.liquor, 50, quantity: 3, volume: 0.7),
        ]).liquor.status,
        SeparateLimitStatus.over,
      );
      expect(
        _sum([
          noVolume,
          _item(DutyFreeCategory.liquor, 401, volume: 0.7),
        ]).liquorOver,
        isTrue,
      );
      expect(
        _sum([noVolume], age: AgeEligibility.ineligible).liquorOver,
        isTrue,
      );
    });

    test('향수도 판정 불가이고, 아는 것만으로 넘으면 초과', () {
      final noVolume = _item(DutyFreeCategory.perfume, 80, id: 'p0');
      final unknown = _sum([noVolume]);
      expect(unknown.perfume.unknownVolumeItems, 1);
      expect(unknown.perfume.status, SeparateLimitStatus.unknown);
      expect(unknown.unknownReasons, contains('향수'));
      final over = _sum([
        noVolume,
        _item(DutyFreeCategory.perfume, 80, volume: 120),
      ]);
      expect(over.perfume.status, SeparateLimitStatus.over);
    });
  });

  group('국내 면세점 구매를 넣지 않는 기준(includesDomesticDutyFreePurchases false)', () {
    DutyFreeRules rulesWithout(String section) {
      final map = sampleRulesMap();
      (map[section] as Map)['includesDomesticDutyFreePurchases'] = false;
      return DutyFreeRules.fromJson(map, receivedAt: DateTime(2026, 12, 4));
    }

    test('출국 면세점 물건이 없으면 그대로 판정한다', () {
      final s = _sum([
        _item(DutyFreeCategory.general, 100),
        _item(DutyFreeCategory.liquor, 50, volume: 0.7, id: 'l'),
      ], rules: rulesWithout('basicAllowance'));
      expect(s.general.unknown, isFalse);
      expect(s.general.remainingUsd, 700);
      expect(s.liquor.status, SeparateLimitStatus.within);
    });

    test('일반: 출국 면세점 물건은 빼고 판정 불가, 빼도 넘으면 초과지만 세금은 계산 불가', () {
      final rules = rulesWithout('basicAllowance');
      final duty = _item(
        DutyFreeCategory.general,
        300,
        id: 'd',
        place: PurchasePlace.departureDutyFree,
      );
      final unknown = _sum([
        _item(DutyFreeCategory.general, 100),
        duty,
      ], rules: rules);
      expect(unknown.general.domesticUnknown, 1);
      expect(unknown.general.spentUsd, 100);
      expect(unknown.general.unknown, isTrue);
      expect(unknown.unknownReasons, contains('일반 물품'));

      final over = _sum([
        _item(DutyFreeCategory.general, 900),
        duty,
      ], rules: rules);
      expect(over.general.over, isTrue);
      expect(over.tax!.estimate, isNull);
      expect(over.tax!.blockedReason, contains('출국 면세점'));

      // 다른 기준(주류)은 출국 면세점 물건도 그대로 넣는다.
      final liquor = _sum([
        _item(
          DutyFreeCategory.liquor,
          50,
          volume: 0.7,
          place: PurchasePlace.departureDutyFree,
        ),
      ], rules: rules);
      expect(liquor.liquor.status, SeparateLimitStatus.within);
    });

    test('주류·담배·향수: 출국 면세점 물건이 있으면 판정 불가, 확정 초과는 유지', () {
      DutyFreeItem duty(DutyFreeCategory c, {double volume = 0.7}) => _item(
        c,
        50,
        id: 'd-${c.name}',
        volume: volume,
        tobaccoType: DutyFreeCodes.cigarette,
        place: PurchasePlace.departureDutyFree,
      );
      final liquor = _sum([
        duty(DutyFreeCategory.liquor),
      ], rules: rulesWithout('liquor'));
      expect(liquor.liquor.domesticUnknown, 1);
      expect(liquor.liquor.status, SeparateLimitStatus.unknown);
      expect(
        _sum([
          duty(DutyFreeCategory.liquor),
          _item(DutyFreeCategory.liquor, 50, quantity: 3, volume: 1),
        ], rules: rulesWithout('liquor')).liquorOver,
        isTrue,
      );

      final tobacco = _sum([
        duty(DutyFreeCategory.tobacco, volume: 20),
      ], rules: rulesWithout('tobacco'));
      expect(tobacco.tobacco.domesticUnknown, 1);
      expect(tobacco.tobacco.status, SeparateLimitStatus.unknown);
      expect(
        _sum([
          duty(DutyFreeCategory.tobacco, volume: 20),
          _cig(11),
        ], rules: rulesWithout('tobacco')).tobaccoOver,
        isTrue,
      );

      final perfume = _sum([
        duty(DutyFreeCategory.perfume, volume: 50),
      ], rules: rulesWithout('perfume'));
      expect(perfume.perfume.domesticUnknown, 1);
      expect(perfume.perfume.status, SeparateLimitStatus.unknown);
    });
  });
}
