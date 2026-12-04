import 'duty_free_travel.dart';

/// 면세 계산의 분류(docs/mockups/duty-free.md 3절). 일반 물품은 금액 한도, 나머지는 별도 기준.
enum DutyFreeCategory {
  general('일반'),
  liquor('주류'),
  tobacco('담배'),
  perfume('향수');

  const DutyFreeCategory(this.label);

  final String label;

  /// 수량 칸 이름.
  String get quantityLabel => switch (this) {
    DutyFreeCategory.general => '수량',
    DutyFreeCategory.liquor => '병 수',
    DutyFreeCategory.tobacco => '수량',
    DutyFreeCategory.perfume => '개수',
  };

  /// 개당 양을 받는 분류인지(주류는 병당 L, 향수는 개당 mL, 담배는 종류의 단위).
  bool get hasVolume => this != DutyFreeCategory.general;

  String get volumeUnit => this == DutyFreeCategory.liquor ? 'L' : 'mL';

  static DutyFreeCategory? byName(Object? name) {
    for (final c in values) {
      if (c.name == name) return c;
    }
    return null;
  }
}

/// 산 곳. 출국 면세점·기내에서 산 것도 한도에 들어간다(예시 기준).
enum PurchasePlace {
  local('현지 상점'),
  departureDutyFree('출국 면세점'),
  inflight('기내 면세');

  const PurchasePlace(this.label);

  final String label;

  static PurchasePlace? byName(Object? name) {
    for (final p in values) {
      if (p.name == name) return p;
    }
    return null;
  }
}

/// 산 물건 하나. [amount]는 [currency]로 낸 합계 금액이다.
class DutyFreeItem {
  const DutyFreeItem({
    required this.id,
    required this.category,
    required this.name,
    required this.quantity,
    required this.volume,
    required this.amount,
    required this.currency,
    required this.place,
    required this.purchasedAt,
    this.needsCheck = false,
    this.tobaccoType,
    this.taxCategory,
  });

  /// 화면에서 고를 수 있는 통화.
  static const List<String> currencies = [
    'JPY',
    'TWD',
    'THB',
    'USD',
    'EUR',
    'KRW',
  ];

  static const int maxNameLength = 40;

  final String id;
  final DutyFreeCategory category;
  final String name;

  /// 병·갑·상자·개 수(1 이상).
  final int quantity;

  /// 개당 양: 주류는 병당 L, 향수는 개당 mL, 담배는 [tobaccoType] 단위(갑당 개비 등).
  /// 일반 물품은 0. 예전 기록의 담배는 0(갑당 양을 모름)이다.
  final double volume;
  final double amount;
  final String currency;
  final PurchasePlace place;
  final DateTime purchasedAt;

  /// 영수증에서 읽었는데 글자가 불확실한 줄.
  final bool needsCheck;

  /// 담배 종류 서버 코드(`CIGARETTE` 등). 담배가 아니거나 모르면 null. 앱이 모르는 코드도
  /// 그대로 둔다.
  final String? tobaccoType;

  /// 일반 물품의 세율 품목 코드(`GENERAL` 등). 고르지 않았으면(예전 기록) null.
  final String? taxCategory;

  /// 분류 전체 양(주류 L, 향수 mL, 담배는 종류 단위). 개당 양을 모르면 0.
  double get totalVolume => category.hasVolume ? quantity * volume : 0;

  DutyFreeItem copyWith({
    DutyFreeCategory? category,
    String? name,
    int? quantity,
    double? volume,
    double? amount,
    String? currency,
    PurchasePlace? place,
    bool? needsCheck,
    String? tobaccoType,
    bool clearTobaccoType = false,
    String? taxCategory,
    bool clearTaxCategory = false,
  }) {
    return DutyFreeItem(
      id: id,
      category: category ?? this.category,
      name: name ?? this.name,
      quantity: quantity ?? this.quantity,
      volume: volume ?? this.volume,
      amount: amount ?? this.amount,
      currency: currency ?? this.currency,
      place: place ?? this.place,
      purchasedAt: purchasedAt,
      needsCheck: needsCheck ?? this.needsCheck,
      tobaccoType: clearTobaccoType ? null : (tobaccoType ?? this.tobaccoType),
      taxCategory: clearTaxCategory ? null : (taxCategory ?? this.taxCategory),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'category': category.name,
    'name': name,
    'quantity': quantity,
    'volume': volume,
    'amount': amount,
    'currency': currency,
    'place': place.name,
    'purchasedAt': purchasedAt.toIso8601String(),
    if (needsCheck) 'needsCheck': true,
    'tobaccoType': ?tobaccoType,
    'taxCategory': ?taxCategory,
  };

  /// 형식이 틀리면 null(그 항목만 버린다). 담배 종류·세율 품목은 형식이 틀리면 그 칸만 모름
  /// (null)으로 두고 물건은 남긴다.
  static DutyFreeItem? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final category = DutyFreeCategory.byName(json['category']);
    final place = PurchasePlace.byName(json['place']);
    final quantity = json['quantity'];
    final volume = json['volume'];
    final amount = json['amount'];
    final currency = json['currency'];
    final at = json['purchasedAt'];
    final purchasedAt = at is String ? DateTime.tryParse(at) : null;
    if (id is! String ||
        id.isEmpty ||
        name is! String ||
        name.trim().isEmpty ||
        category == null ||
        place == null ||
        quantity is! int ||
        quantity < 1 ||
        volume is! num ||
        volume < 0 ||
        amount is! num ||
        amount < 0 ||
        currency is! String ||
        !currencies.contains(currency) ||
        purchasedAt == null) {
      return null;
    }
    return DutyFreeItem(
      id: id,
      category: category,
      name: name,
      quantity: quantity,
      volume: volume.toDouble(),
      amount: amount.toDouble(),
      currency: currency,
      place: place,
      purchasedAt: purchasedAt,
      needsCheck: json['needsCheck'] == true,
      tobaccoType: category == DutyFreeCategory.tobacco
          ? _code(json['tobaccoType'])
          : null,
      taxCategory: category == DutyFreeCategory.general
          ? _code(json['taxCategory'])
          : null,
    );
  }

  static String? _code(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;
}

/// 기기에 저장하는 면세 기록 한 벌: 지금 여행과 그 여행에서 산 물건, 지난 여행 요약.
class DutyFreeTrip {
  const DutyFreeTrip({
    this.birthYear,
    this.legacyAdult,
    this.travel,
    this.items = const [],
    this.receiptKeys = const {},
    this.pastTrips = const [],
  });

  static const DutyFreeTrip empty = DutyFreeTrip();

  /// 출생 연도. 주류·담배 나이 기준에만 쓴다. 입력 전이면 null(나이 모름). 여행을 마쳐도
  /// 남긴다. 기기에만 저장한다.
  final int? birthYear;

  /// 예전(schema 1) 기록의 "만 19세 이상" 답. 판정에는 쓰지 않고(다시 묻는다) 지우지 않고
  /// 보존만 한다. 없으면 null.
  final bool? legacyAdult;

  /// 지금 여행. null이면 여행 없음(나라를 고르기 전이거나 여행을 마친 뒤).
  final DutyFreeTravel? travel;
  final List<DutyFreeItem> items;

  /// 이미 넣은 영수증(가게·날짜·합계·통화). 같은 영수증을 다시 넣을 때 경고한다.
  final Set<String> receiptKeys;

  /// 지난 여행 요약. 최근에 마친 여행이 앞이다.
  final List<PastDutyFreeTrip> pastTrips;

  DutyFreeTrip copyWith({
    int? birthYear,
    bool clearBirthYear = false,
    DutyFreeTravel? travel,
    bool clearTravel = false,
    List<DutyFreeItem>? items,
    Set<String>? receiptKeys,
    List<PastDutyFreeTrip>? pastTrips,
  }) {
    return DutyFreeTrip(
      birthYear: clearBirthYear ? null : (birthYear ?? this.birthYear),
      legacyAdult: legacyAdult,
      travel: clearTravel ? null : (travel ?? this.travel),
      items: items ?? this.items,
      receiptKeys: receiptKeys ?? this.receiptKeys,
      pastTrips: pastTrips ?? this.pastTrips,
    );
  }
}
