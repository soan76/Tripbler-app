import 'dart:async';
import 'dart:convert';

import 'package:tripbler/models/duty_free/duty_free_rates.dart';
import 'package:tripbler/models/duty_free/duty_free_rules.dart';
import 'package:tripbler/services/duty_free/duty_free_rates_service.dart';
import 'package:tripbler/services/duty_free/duty_free_rules_service.dart';
import 'package:tripbler/services/exchange_rate_api_service.dart';
import 'package:tripbler/services/local_storage_service.dart';

/// 서버 `GET /api/v1/duty-free/rules?country=KR` 응답 예시
/// (backend/src/main/resources/duty-free/rules-kr.json 값, 2026-12-04).
const String sampleRulesJson = r'''
{
  "country": "KR",
  "countryName": "대한민국",
  "rulesVersion": "KR-2026-12-04",
  "checkedDate": "2026-12-04",
  "currency": "USD",
  "basicAllowance": { "limitUsd": 800, "includesDomesticDutyFreePurchases": true, "sourceIds": ["customs-rule-48"] },
  "agriculturalProducts": { "maxKgPerItem": 5, "maxTotalKg": 40, "maxTotalPriceKrw": 100000, "countsTowardBasicAllowance": true, "sourceIds": ["kcs-traveler-guide"] },
  "ageRestriction": { "minimumAge": 19, "ageBasis": "BIRTH_YEAR", "appliesTo": ["LIQUOR", "TOBACCO"], "sourceIds": ["customs-rule-48"] },
  "liquor": { "maxTotalLiters": 2, "maxTotalUsd": 400, "maxBottles": null, "includesDomesticDutyFreePurchases": true, "wholeItemTaxedWhenExceeded": true, "sourceIds": ["customs-rule-48"] },
  "tobacco": {
    "singleTypeOnly": true, "includesDomesticDutyFreePurchases": true, "wholeItemTaxedWhenExceeded": true,
    "types": [
      { "type": "CIGARETTE", "quantity": 200, "unit": "STICK" },
      { "type": "CIGAR", "quantity": 50, "unit": "STICK" },
      { "type": "HEATED_TOBACCO", "quantity": 200, "unit": "STICK" },
      { "type": "NICOTINE_LIQUID", "quantity": 20, "unit": "MILLILITER" },
      { "type": "E_CIGARETTE_OTHER", "quantity": 110, "unit": "GRAM" },
      { "type": "OTHER_TOBACCO", "quantity": 250, "unit": "GRAM" }
    ],
    "sourceIds": ["customs-rule-48"]
  },
  "perfume": { "maxMilliliters": 100, "includesDomesticDutyFreePurchases": true, "wholeItemTaxedWhenExceeded": true, "sourceIds": ["customs-rule-48"] },
  "selfReport": { "reductionRate": 0.30, "maxReductionKrw": 200000, "sourceIds": ["customs-act-96"] },
  "undeclaredPenalty": { "rate": 0.40, "repeatRate": 0.60, "sourceIds": ["kcs-traveler-guide"] },
  "simplifiedTaxRates": {
    "generalRate": 0.15,
    "generalRateExcludedCategories": ["LIQUOR", "TOBACCO", "HIGH_END_FUR", "HIGH_END_CARPET", "HIGH_END_FURNITURE", "PASSENGER_CAR", "HUNTING_GUN"],
    "categoryRates": [
      { "category": "GAMING_MACHINE", "rate": 0.47, "baseAmountKrw": null, "thresholdKrw": null },
      { "category": "JEWELRY_PRECIOUS_METAL", "rate": 0.45, "baseAmountKrw": 721200, "thresholdKrw": 4808000 },
      { "category": "LUXURY_WATCH_BAG", "rate": 0.45, "baseAmountKrw": 288450, "thresholdKrw": 1923000 },
      { "category": "FUR_PRODUCT", "rate": 0.19, "baseAmountKrw": null, "thresholdKrw": null },
      { "category": "LEATHER_TEXTILE_FOOTWEAR", "rate": 0.18, "baseAmountKrw": null, "thresholdKrw": null },
      { "category": "DEER_ANTLER", "rate": 0.21, "baseAmountKrw": null, "thresholdKrw": null }
    ],
    "sourceIds": ["customs-decree-96", "customs-act-81"]
  },
  "sources": [
    { "id": "customs-rule-48", "title": "관세법 시행규칙 제48조", "url": "https://www.law.go.kr/법령/관세법시행규칙/제48조", "version": "[시행 2026. 7. 31.]", "checkedDate": "2026-12-04" }
  ],
  "notes": ["면세 여부와 세액은 세관 심사로 정해진다."]
}
''';

/// [sampleRulesJson]을 고쳐 쓴 JSON 객체(테스트마다 새 복사본).
Map<String, dynamic> sampleRulesMap() =>
    jsonDecode(sampleRulesJson) as Map<String, dynamic>;

/// [sampleRulesJson]을 읽은 규칙.
DutyFreeRules sampleRules({DateTime? receivedAt, bool stale = false}) =>
    DutyFreeRules.fromJson(
      sampleRulesMap(),
      receivedAt: receivedAt ?? DateTime(2026, 11, 28, 14, 20),
      stale: stale,
    );

/// 테스트 환율(통화 1단위 = ? USD). 1 USD = 1,390원.
DutyFreeRates sampleRates({DateTime? fetchedAt, bool stale = false}) =>
    DutyFreeRates(
      usdPerUnit: const {
        'USD': 1,
        'JPY': 0.0067,
        'TWD': 0.031,
        'THB': 0.028,
        'EUR': 1.08,
        'KRW': 1 / 1390,
      },
      fetchedAt: fetchedAt ?? DateTime(2026, 11, 28, 14, 20),
      stale: stale,
    );

/// 정해 둔 규칙을 주거나 실패하는 규칙 Service 대역.
class FakeDutyFreeRulesService extends DutyFreeRulesService {
  FakeDutyFreeRulesService({DutyFreeRules? rules, this.fail = false})
    : _rules = rules;

  final DutyFreeRules? _rules;
  final bool fail;
  int calls = 0;

  @override
  Future<DutyFreeRules> fetch({String country = 'KR'}) async {
    calls++;
    if (fail) throw const DutyFreeRulesException('테스트 실패');
    return _rules ?? sampleRules();
  }
}

/// 정해 둔 환율을 주거나 실패하는 환율 Service 대역.
///
/// [cached]는 저장값([loadCached])이고, 받기에 실패하면 실제 Service처럼 그것을 돌려준다.
/// [gate]가 있으면 받기는 그것이 끝날 때까지 기다린다(늦은 응답).
class FakeDutyFreeRatesService extends DutyFreeRatesService {
  FakeDutyFreeRatesService({
    DutyFreeRates? rates,
    this.fail = false,
    this.cached,
    this.gate,
  }) : _rates = rates,
       super(
         api: ExchangeRateApiService(),
         storage: LocalStorageService(),
         maxCacheAge: const Duration(days: 3),
       );

  final DutyFreeRates? _rates;
  bool fail;
  DutyFreeRates? cached;
  Completer<void>? gate;
  int calls = 0;

  @override
  Future<DutyFreeRates?> loadCached() async => cached;

  @override
  Future<DutyFreeRates> fetch() async {
    calls++;
    final wait = gate;
    if (wait != null) await wait.future;
    if (fail) {
      final saved = cached;
      if (saved != null) return saved;
      throw Exception('테스트 환율 실패');
    }
    return _rates ?? sampleRates();
  }
}
