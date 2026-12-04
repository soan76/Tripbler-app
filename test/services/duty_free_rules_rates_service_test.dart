import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tripbler/models/duty_free/duty_free_rules.dart';
import 'package:tripbler/models/exchange_rate_response.dart';
import 'package:tripbler/services/duty_free/duty_free_rates_service.dart';
import 'package:tripbler/services/duty_free/duty_free_rules_service.dart';
import 'package:tripbler/services/exchange_rate_api_service.dart';
import 'package:tripbler/services/local_storage_service.dart';

import '../helpers/duty_free_rules_fixture.dart';

class _FakeApi extends ExchangeRateApiService {
  _FakeApi(this.respond);

  Future<ExchangeRateResponse> Function() respond;
  String? base;
  List<String>? targets;

  @override
  Future<ExchangeRateResponse> fetchLatestRatesResponse({
    required String baseCurrency,
    required List<String> targetCurrencies,
  }) {
    base = baseCurrency;
    targets = targetCurrencies;
    return respond();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('규칙 읽기', () {
    test('모르는 코드는 버리지 않고, 병 수 기준이 없으면 null, 농산물 칸은 쓰지 않는다', () {
      final map = sampleRulesMap();
      (map['simplifiedTaxRates']['categoryRates'] as List).add({
        'category': 'NEW_TAX',
        'rate': 0.2,
        'baseAmountKrw': null,
        'thresholdKrw': null,
      });
      map['ageRestriction']['appliesTo'] = ['LIQUOR', 'TOBACCO', 'NEW_THING'];
      final rules = DutyFreeRules.fromJson(map, receivedAt: DateTime(2026));
      expect(rules.generalLimitUsd, 800);
      expect(rules.liquorMaxBottles, isNull);
      expect(rules.ageAppliesTo, contains('NEW_THING'));
      expect(rules.taxCategories, contains('NEW_TAX'));
      expect(rules.tobaccoLimits['CIGARETTE']!.quantity, 200);
      expect(rules.categoryRates['LUXURY_WATCH_BAG']!.thresholdKrw, 1923000);
    });

    test('판정에 필요한 값이 없으면 FormatException', () {
      final map = sampleRulesMap();
      (map['basicAllowance'] as Map).remove('limitUsd');
      expect(
        () => DutyFreeRules.fromJson(map, receivedAt: DateTime(2026)),
        throwsFormatException,
      );
    });

    test('기준별 국내 면세점 포함 여부를 읽고, 빠지거나 bool이 아니면 FormatException', () {
      final rules = sampleRules();
      expect(rules.generalIncludesDomestic, isTrue);
      expect(rules.liquorIncludesDomestic, isTrue);
      expect(rules.tobaccoIncludesDomestic, isTrue);
      expect(rules.perfumeIncludesDomestic, isTrue);
      expect(rules.asStale().perfumeIncludesDomestic, isTrue);

      final off = sampleRulesMap();
      off['perfume']['includesDomesticDutyFreePurchases'] = false;
      final parsed = DutyFreeRules.fromJson(off, receivedAt: DateTime(2026));
      expect(parsed.perfumeIncludesDomestic, isFalse);
      expect(parsed.asStale().perfumeIncludesDomestic, isFalse);

      for (final section in [
        'basicAllowance',
        'liquor',
        'tobacco',
        'perfume',
      ]) {
        final missing = sampleRulesMap();
        (missing[section] as Map).remove('includesDomesticDutyFreePurchases');
        expect(
          () => DutyFreeRules.fromJson(missing, receivedAt: DateTime(2026)),
          throwsFormatException,
          reason: section,
        );
        final wrong = sampleRulesMap();
        wrong[section]['includesDomesticDutyFreePurchases'] = 'true';
        expect(
          () => DutyFreeRules.fromJson(wrong, receivedAt: DateTime(2026)),
          throwsFormatException,
          reason: section,
        );
      }
    });
  });

  group('규칙 Service', () {
    test('받으면 저장하고 인증 헤더를 붙이지 않는다', () async {
      http.Request? sent;
      final service = DutyFreeRulesService(
        client: MockClient((request) async {
          sent = request;
          return http.Response.bytes(utf8.encode(sampleRulesJson), 200);
        }),
        now: () => DateTime(2026, 12, 4, 9),
      );
      final rules = await service.fetch();
      expect(rules.stale, isFalse);
      expect(rules.rulesVersion, 'KR-2026-12-04');
      expect(sent!.url.path, '/api/v1/duty-free/rules');
      expect(sent!.url.queryParameters['country'], 'KR');
      expect(sent!.headers.containsKey('Authorization'), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(DutyFreeRulesService.cacheKey('KR')), isNotNull);
    });

    test('실패하면 저장된 규칙을 오래된 값으로, 없으면 예외', () async {
      final ok = DutyFreeRulesService(
        client: MockClient(
          (_) async => http.Response.bytes(utf8.encode(sampleRulesJson), 200),
        ),
        now: () => DateTime(2026, 12, 4, 9),
      );
      final failing = DutyFreeRulesService(
        client: MockClient((_) async => http.Response('down', 503)),
      );
      await expectLater(
        failing.fetch(),
        throwsA(isA<DutyFreeRulesException>()),
      );
      await ok.fetch();
      final cached = await failing.fetch();
      expect(cached.stale, isTrue);
      expect(cached.receivedAt, DateTime(2026, 12, 4, 9));
    });

    test('형식이 틀린 응답은 저장하지 않는다', () async {
      final service = DutyFreeRulesService(
        client: MockClient((_) async => http.Response('{"country":"KR"}', 200)),
      );
      await expectLater(
        service.fetch(),
        throwsA(isA<DutyFreeRulesException>()),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(DutyFreeRulesService.cacheKey('KR')), isNull);
    });
  });

  group('환율 Service', () {
    final fetchedAt = DateTime(2026, 12, 4, 9);
    ExchangeRateResponse usd(Map<String, double> rates) => ExchangeRateResponse(
      baseCurrency: 'USD',
      rates: rates,
      rateDate: null,
      fetchedAt: fetchedAt,
    );

    test('USD 기준으로 받아 통화 1단위 = ? USD로 바꾸고, 없는 통화(TWD)는 비운다', () async {
      final api = _FakeApi(
        () async => usd({'JPY': 150, 'KRW': 1400, 'EUR': 0.9}),
      );
      final service = DutyFreeRatesService(
        api: api,
        storage: LocalStorageService(),
        maxCacheAge: const Duration(days: 3),
      );
      final rates = await service.fetch();
      expect(api.base, 'USD');
      expect(api.targets, isNot(contains('USD')));
      expect(api.targets, contains('TWD'));
      expect(rates.toUsd(1500, 'JPY'), closeTo(10, 1e-9));
      expect(rates.toUsd(5, 'USD'), 5);
      expect(rates.krwPerUsd, closeTo(1400, 1e-9));
      expect(rates.toUsd(100, 'TWD'), isNull);
    });

    test('환율 화면 캐시와 다른 키에 저장하고, 실패하면 기간 안의 저장값을 오래된 값으로', () async {
      final api = _FakeApi(() async => usd({'JPY': 150, 'KRW': 1400}));
      var now = fetchedAt.add(const Duration(hours: 1));
      final storage = LocalStorageService();
      final service = DutyFreeRatesService(
        api: api,
        storage: storage,
        maxCacheAge: const Duration(days: 3),
        now: () => now,
      );
      await service.fetch();
      expect(await storage.loadCachedRates(baseCurrency: 'USD'), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('exchange_cached_rates_dutyFree_USD'), isNotNull);

      api.respond = () async => throw Exception('offline');
      final cached = await service.fetch();
      expect(cached.stale, isTrue);
      expect(cached.fetchedAt, fetchedAt);
      expect(cached.toUsd(150, 'JPY'), closeTo(1, 1e-9));

      now = fetchedAt.add(const Duration(days: 3));
      await expectLater(service.fetch(), throwsException);
    });

    test('저장값만 먼저 읽는다: 기간 안이면 오래된 값, 지나거나 없으면 null', () async {
      final api = _FakeApi(() async => usd({'JPY': 150, 'KRW': 1400}));
      var now = fetchedAt.add(const Duration(hours: 1));
      final service = DutyFreeRatesService(
        api: api,
        storage: LocalStorageService(),
        maxCacheAge: const Duration(days: 3),
        now: () => now,
      );
      expect(await service.loadCached(), isNull);
      await service.fetch();
      final cached = await service.loadCached();
      expect(cached!.stale, isTrue);
      expect(cached.fetchedAt, fetchedAt);
      now = fetchedAt.add(const Duration(days: 3));
      expect(await service.loadCached(), isNull);
    });
  });
}
