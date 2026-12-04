import '../../models/duty_free/duty_free_item.dart';
import '../../models/duty_free/duty_free_rates.dart';
import '../exchange_rate_api_service.dart';
import '../local_storage_service.dart';

/// 면세 계산용 USD 기준 환율. 기존 환율 API([ExchangeRateApiService])와 환율 캐시 형식
/// ([LocalStorageService]의 scope 저장)를 그대로 쓰고, 환율 화면 저장값과는 키만 나눈다.
///
/// 받지 못하면 [maxCacheAge] 안의 저장값을 `stale`로 돌려주고, 없으면 원래 예외를 던진다.
/// 저장값을 먼저 보이려면 [loadCached]를 쓴다. 서버가 주지 않은 통화(Frankfurter에 없는 TWD
/// 등)는 비어 있다.
class DutyFreeRatesService {
  DutyFreeRatesService({
    required ExchangeRateApiService api,
    required LocalStorageService storage,
    required this.maxCacheAge,
    DateTime Function()? now,
  }) : _api = api,
       _storage = storage,
       _now = now ?? DateTime.now;

  static const String scope = 'dutyFree';
  static const String baseCurrency = 'USD';

  final ExchangeRateApiService _api;
  final LocalStorageService _storage;
  final DateTime Function() _now;

  /// 저장값을 쓸 수 있는 기간(환율 화면과 같은 값).
  final Duration maxCacheAge;

  /// 물건에 고를 수 있는 통화 중 USD를 뺀 것.
  static List<String> get targets => [
    for (final c in DutyFreeItem.currencies)
      if (c != baseCurrency) c,
  ];

  Future<DutyFreeRates> fetch() async {
    try {
      final response = await _api.fetchLatestRatesResponse(
        baseCurrency: baseCurrency,
        targetCurrencies: targets,
      );
      await _save(response.rates, response.fetchedAt);
      return DutyFreeRates.fromUsdBase(
        response.rates,
        fetchedAt: response.fetchedAt,
        stale: response.stale,
      );
    } catch (_) {
      final cached = await loadCached();
      if (cached != null) return cached;
      rethrow;
    }
  }

  /// [maxCacheAge] 안의 저장값(`stale`). 없거나 오래됐거나 읽지 못하면 null.
  Future<DutyFreeRates?> loadCached() async {
    try {
      final rates = await _storage.loadScopedCachedRates(
        scope: scope,
        baseCurrency: baseCurrency,
      );
      final updated = await _storage.loadScopedLastUpdated(
        scope: scope,
        baseCurrency: baseCurrency,
      );
      if (rates == null || updated == null) return null;
      if (_now().difference(updated) >= maxCacheAge) return null;
      return DutyFreeRates.fromUsdBase(rates, fetchedAt: updated, stale: true);
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(Map<String, double> rates, DateTime fetchedAt) async {
    try {
      await _storage.saveScopedCachedRates(
        scope: scope,
        baseCurrency: baseCurrency,
        rates: rates,
      );
      await _storage.saveScopedLastUpdated(
        scope: scope,
        baseCurrency: baseCurrency,
        dateTime: fetchedAt,
      );
    } catch (_) {}
  }
}
