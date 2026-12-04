/// 서버 면세 규칙의 코드(담배 종류·단위·세율 품목·나이 적용 품목)와 화면 글자.
///
/// 코드는 열거형으로 바꾸지 않고 서버 문자열 그대로 저장·비교한다. 앱이 모르는 코드가
/// 와도 버리지 않고 남겨, 판정에 필요한 식별 정보를 잃지 않게 한다
/// (docs/superpowers/specs/2026-12-04-duty-free-rules-app-model-design.md 11-5).
library;

/// 담배 한 종류의 입력 글자: 수량 칸("갑 수"), 개당 양 칸("갑당 개비"), 수량 단위("갑").
typedef TobaccoWords = ({String count, String countUnit, String perUnit});

abstract final class DutyFreeCodes {
  // 담배 종류(관세법 시행규칙 제48조 제3항 표).
  static const String cigarette = 'CIGARETTE';
  static const String cigar = 'CIGAR';
  static const String heatedTobacco = 'HEATED_TOBACCO';
  static const String nicotineLiquid = 'NICOTINE_LIQUID';
  static const String eCigaretteOther = 'E_CIGARETTE_OTHER';
  static const String otherTobacco = 'OTHER_TOBACCO';

  /// 앱이 이름과 단위를 아는 담배 종류. 규칙을 받지 못했을 때 고를 목록이기도 하다.
  static const List<String> knownTobaccoTypes = [
    cigarette,
    heatedTobacco,
    cigar,
    nicotineLiquid,
    eCigaretteOther,
    otherTobacco,
  ];

  // 담배 단위.
  static const String stick = 'STICK';
  static const String milliliter = 'MILLILITER';
  static const String gram = 'GRAM';

  // 나이 기준·적용 품목.
  static const String birthYearBasis = 'BIRTH_YEAR';
  static const String liquor = 'LIQUOR';
  static const String tobacco = 'TOBACCO';
  static const String perfume = 'PERFUME';

  /// 일반 세율(간이세율 제4호)을 쓰는 품목. 서버 코드가 아니라 앱 코드다.
  static const String generalTax = 'GENERAL';

  /// 앱이 이름을 아는 세율 품목(일반 물품에 고른다). 규칙을 받지 못했을 때 고를 목록이다.
  static const List<String> knownTaxCategories = [
    generalTax,
    'LUXURY_WATCH_BAG',
    'JEWELRY_PRECIOUS_METAL',
    'LEATHER_TEXTILE_FOOTWEAR',
    'FUR_PRODUCT',
    'DEER_ANTLER',
    'GAMING_MACHINE',
    'HIGH_END_FUR',
    'HIGH_END_CARPET',
    'HIGH_END_FURNITURE',
    'PASSENGER_CAR',
    'HUNTING_GUN',
  ];

  static const Map<String, String> _tobaccoLabels = {
    cigarette: '궐련',
    heatedTobacco: '궐련형 전자담배',
    cigar: '엽궐련',
    nicotineLiquid: '니코틴 용액',
    eCigaretteOther: '기타 유형 전자담배',
    otherTobacco: '그 밖의 담배',
  };

  static const Map<String, String> _knownTobaccoUnits = {
    cigarette: stick,
    heatedTobacco: stick,
    cigar: stick,
    nicotineLiquid: milliliter,
    eCigaretteOther: gram,
    otherTobacco: gram,
  };

  static const Map<String, String> _taxLabels = {
    generalTax: '일반',
    'LUXURY_WATCH_BAG': '고급 시계·가방',
    'JEWELRY_PRECIOUS_METAL': '보석·귀금속',
    'LEATHER_TEXTILE_FOOTWEAR': '가죽·섬유·신발',
    'FUR_PRODUCT': '모피 제품',
    'DEER_ANTLER': '녹용',
    'GAMING_MACHINE': '투전기·오락기',
    'HIGH_END_FUR': '고급 모피',
    'HIGH_END_CARPET': '고급 융단',
    'HIGH_END_FURNITURE': '고급 가구',
    'PASSENGER_CAR': '승용차',
    'HUNTING_GUN': '수렵용 총포',
  };

  /// 담배 종류 이름. 모르는 코드는 코드를 그대로 보인다.
  static String tobaccoLabel(String code) =>
      _tobaccoLabels[code] ?? '담배($code)';

  /// 앱이 아는 담배 종류의 단위. 모르면 null(규칙의 단위를 쓴다).
  static String? knownTobaccoUnit(String code) => _knownTobaccoUnits[code];

  /// 단위 글자. 모르는 단위는 null.
  static String? unitLabel(String? unit) => switch (unit) {
    stick => '개비',
    milliliter => 'mL',
    gram => 'g',
    _ => null,
  };

  /// 담배 종류에 맞는 입력 글자(설계 11-4). [unit]은 그 종류의 단위 코드다.
  static TobaccoWords tobaccoWords(String code, String? unit) {
    final u = unitLabel(unit) ?? '양';
    return switch (code) {
      cigarette ||
      heatedTobacco => (count: '갑 수', countUnit: '갑', perUnit: '갑당 $u'),
      cigar => (count: '상자 수', countUnit: '상자', perUnit: '상자당 $u'),
      nicotineLiquid => (count: '병 수', countUnit: '병', perUnit: '병당 $u'),
      _ => (count: '개수', countUnit: '개', perUnit: '개당 $u'),
    };
  }

  /// 세율 품목 이름. 모르는 코드는 코드를 그대로 보인다.
  static String taxLabel(String code) => _taxLabels[code] ?? '품목($code)';
}
