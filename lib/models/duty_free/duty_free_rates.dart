/// 면세 계산용 환율(USD 기준). 규칙([DutyFreeRules])과 따로 받는다.
///
/// 기존 환율 API를 `base=USD`로 부른 응답(1 USD = ? 통화)을 통화 1단위 = ? USD로 바꿔 둔다.
/// 서버가 주지 않은 통화(예: Frankfurter에 없는 TWD)는 비어 있고, 추정하지 않는다.
class DutyFreeRates {
  const DutyFreeRates({
    required this.usdPerUnit,
    required this.fetchedAt,
    this.stale = false,
  });

  /// `base=USD` 응답의 환율(1 USD = [perUsd] 통화)로 만든다. 0 이하·무한대 값은 버린다.
  factory DutyFreeRates.fromUsdBase(
    Map<String, double> perUsd, {
    required DateTime fetchedAt,
    bool stale = false,
  }) {
    return DutyFreeRates(
      usdPerUnit: {
        'USD': 1,
        for (final e in perUsd.entries)
          if (e.key != 'USD' && e.value.isFinite && e.value > 0)
            e.key: 1 / e.value,
      },
      fetchedAt: fetchedAt,
      stale: stale,
    );
  }

  /// 통화 1단위가 몇 달러인지. 없는 통화는 환산하지 못한다.
  final Map<String, double> usdPerUnit;

  /// 서버가 환율을 가져온 시각.
  final DateTime fetchedAt;

  /// 새로 받지 못해 저장된 값을 쓰는지.
  final bool stale;

  /// 1 USD가 몇 원인지. 원화 환율이 없으면 null.
  double? get krwPerUsd {
    final krw = usdPerUnit['KRW'];
    return krw == null || krw <= 0 ? null : 1 / krw;
  }

  /// [amount] [currency]를 달러로. 환율이 없으면 null.
  double? toUsd(double amount, String currency) {
    final rate = usdPerUnit[currency];
    return rate == null ? null : amount * rate;
  }

  /// 달러를 [currency]로. 환율이 없으면 null.
  double? fromUsd(double usd, String currency) {
    final rate = usdPerUnit[currency];
    return rate == null || rate == 0 ? null : usd / rate;
  }
}
