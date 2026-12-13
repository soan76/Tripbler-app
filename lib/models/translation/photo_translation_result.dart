import 'package:flutter/foundation.dart' show immutable;

/// 사진 번역 응답(`POST /api/v1/translation/photo`)의 문단 번역 출처.
enum PhotoTranslationSource {
  /// AI가 사진을 보고 번역했다.
  ai,

  /// 사진은 못 쓰고 OCR 텍스트만으로 번역했다.
  ocrText,

  /// 원문과 번역 언어가 같아 서버에 보내지 않았다. 앱에서만 쓰며 서버 값이 아니다.
  original,

  /// 사진은 보내지 않고 기기에서 읽은 글자만 번역했다(기본 방식). 앱에서만 쓰며 서버 값이 아니다.
  deviceText,

  /// 기기에 설치된 번역 모델을 사용했다.
  offline;

  /// 서버 값(`AI`·`OCR_TEXT`)만 받는다. 그 밖의 값은 [FormatException]이다.
  static PhotoTranslationSource fromServer(Object? value) {
    return switch (value) {
      'AI' => PhotoTranslationSource.ai,
      'OCR_TEXT' => PhotoTranslationSource.ocrText,
      _ => throw const FormatException('translationSource 값이 올바르지 않습니다.'),
    };
  }
}

/// 가격에 붙여 보여 줄 통화. [estimated]면 원문에 통화가 적혀 있지 않아 원문 언어로 짐작한 통화다.
typedef PhotoPriceCurrency = ({String code, bool estimated});

// 통화를 짐작해도 되는 가격 글자: 앞에 `$`·`¥`·`￥`(선택)와 숫자만(천 단위 쉼표, 소수 1~2자리).
// `%`, 앞 부호·괄호, `:`(시각), 단위 글자(OZ, ml 등)가 붙으면 가격으로 보지 않는다.
// 문단 분리용 `isStandalonePrice`보다 좁다.
final _estimablePrice = RegExp(
  r'^\s*([$¥￥]?)\s*(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{1,2})?\s*$',
);

@immutable
class PhotoPrice {
  const PhotoPrice({
    required this.text,
    required this.amount,
    required this.currency,
    required this.confirmed,
    this.krwAmount,
    this.krwRate,
    this.rateFetchedAt,
    this.rateStale = false,
    this.currencyExplicit = false,
  });

  /// 원문에 적힌 가격 그대로(예: `980円`).
  final String text;

  /// 금액. 확정하지 못한 가격이라도 서버가 금액을 읽었으면 들어 있고, 읽지 못했으면 null.
  /// 확정 여부는 [confirmed]로 판단한다.
  final double? amount;
  final String? currency;

  /// 금액과 통화를 서버가 확정했는지. 아니면 환산값이 없다.
  final bool confirmed;

  /// 원화로 바꾼 금액. 확정하지 못했거나 환율이 없으면 null.
  final double? krwAmount;

  /// 1 [currency]당 원화.
  final double? krwRate;

  /// 환율을 받아 온 시각. 서버는 시간대 없이 보내므로 기기 시각으로 읽는다.
  final DateTime? rateFetchedAt;

  /// 환율 제공자 장애로 마지막 성공 환율을 썼으면 true.
  final bool rateStale;

  /// 원문에 이 금액의 통화가 코드(`USD`)나 단위(`円`·`원`)로 적혀 있는지(서버 판정).
  /// `$`·`¥` 기호만 있거나 AI가 짐작한 통화면 false다.
  final bool currencyExplicit;

  /// 표시할 통화. 원문에 적힌 통화가 있으면 그 통화를 확인된 통화로 쓴다.
  ///
  /// 없으면 가격으로만 이뤄진 조각(`4.0`, `$4.0`, `¥500`)일 때에 한해 원문 언어로 짐작한다(영어 → USD,
  /// 일본어 → JPY). `8 OZ` 같은 용량·시간, `50%`·`-100`, 그 밖의 언어는 짐작하지 않고 null(원문 표기 그대로)이다.
  /// 기호가 짐작과 어긋나면(영어 원문의 `¥500`, 일본어 원문의 `$4.0`) 짐작하지 않는다.
  PhotoPriceCurrency? currencyFor(String sourceLanguageCode) {
    final code = currency;
    if (currencyExplicit && code != null) {
      return (code: code, estimated: false);
    }
    final match = _estimablePrice.firstMatch(text);
    if (amount == null || match == null) {
      return null;
    }
    final estimated = switch (sourceLanguageCode
        .split('-')
        .first
        .toLowerCase()) {
      'en' => 'USD',
      'ja' => 'JPY',
      _ => null,
    };
    final symbolCurrency = switch (match.group(1)) {
      r'$' => 'USD',
      '¥' || '￥' => 'JPY',
      _ => null,
    };
    if (estimated == null ||
        (symbolCurrency != null && symbolCurrency != estimated)) {
      return null;
    }
    return (code: estimated, estimated: true);
  }

  factory PhotoPrice.fromJson(Map<String, dynamic> json) {
    final fetchedAt = json['rateFetchedAt'];
    final rawCurrency = json['currency'];
    final currency = rawCurrency is String ? rawCurrency : null;
    final confirmed = json['confirmed'] == true;

    return PhotoPrice(
      text: _requiredString(json, 'text'),
      amount: _optionalDouble(json['amount']),
      currency: currency,
      confirmed: confirmed,
      krwAmount: _optionalDouble(json['krwAmount']),
      krwRate: _optionalDouble(json['krwRate']),
      rateFetchedAt: fetchedAt is String
          ? DateTime.tryParse(fetchedAt.trim())
          : null,
      rateStale: json['rateStale'] == true,
      // 예전 서버는 이 필드가 없고, 통화가 확실할 때만 confirmed=true로 보냈다.
      currencyExplicit: json.containsKey('currencyExplicit')
          ? json['currencyExplicit'] == true
          : confirmed && currency != null,
    );
  }
}

@immutable
class TranslatedParagraph {
  const TranslatedParagraph({
    required this.id,
    required this.original,
    required this.translated,
    required this.uncertain,
    required this.source,
    this.pronunciation,
    this.prices = const <PhotoPrice>[],
  });

  final String id;
  final String original;
  final String translated;

  /// 읽기·번역이 불확실한 문단.
  final bool uncertain;
  final PhotoTranslationSource source;

  /// 원문을 소리 나는 대로 적은 한글(참고용). 없으면 null.
  final String? pronunciation;
  final List<PhotoPrice> prices;

  factory TranslatedParagraph.fromJson(Map<String, dynamic> json) {
    final rawPrices = json['prices'];

    if (rawPrices != null && rawPrices is! List) {
      throw const FormatException('prices가 목록이 아닙니다.');
    }

    final pronunciation = json['pronunciation'];

    return TranslatedParagraph(
      id: _requiredString(json, 'id'),
      original: _requiredString(json, 'original'),
      translated: _requiredString(json, 'translated'),
      uncertain: json['uncertain'] == true,
      source: PhotoTranslationSource.fromServer(json['translationSource']),
      pronunciation: pronunciation is String && pronunciation.trim().isNotEmpty
          ? pronunciation
          : null,
      prices: List<PhotoPrice>.unmodifiable(
        (rawPrices as List? ?? const []).map((raw) {
          if (raw is! Map<String, dynamic>) {
            throw const FormatException('가격 항목이 객체가 아닙니다.');
          }

          return PhotoPrice.fromJson(raw);
        }),
      ),
    );
  }
}

/// 사진 번역 응답. 응답에 없는 문단은 결과에서도 빠진다(호출부가 원문을 그대로 둔다).
@immutable
class PhotoTranslationResult {
  const PhotoTranslationResult({
    required this.sourceLanguageCode,
    required this.targetLanguageCode,
    required this.paragraphs,
    this.simulated = false,
  });

  final String sourceLanguageCode;
  final String targetLanguageCode;
  final List<TranslatedParagraph> paragraphs;

  /// 개발용 가짜 번역 결과인지(`fake_photo_translation.dart`). 서버 응답은 항상 false다.
  final bool simulated;

  /// 요청에 없는 ID는 버리고, 같은 ID가 다시 나오면 처음 것만 쓴다.
  /// 형식이 맞지 않으면 [FormatException]을 던진다.
  static PhotoTranslationResult fromJson(
    Map<String, dynamic> json, {
    required Set<String> requestedIds,
  }) {
    final rawParagraphs = json['paragraphs'];

    if (rawParagraphs is! List) {
      throw const FormatException('paragraphs가 목록이 아닙니다.');
    }

    final seen = <String>{};
    final paragraphs = <TranslatedParagraph>[];

    for (final raw in rawParagraphs) {
      if (raw is! Map<String, dynamic>) {
        throw const FormatException('문단 항목이 객체가 아닙니다.');
      }

      final paragraph = TranslatedParagraph.fromJson(raw);

      if (requestedIds.contains(paragraph.id) && seen.add(paragraph.id)) {
        paragraphs.add(paragraph);
      }
    }

    return PhotoTranslationResult(
      sourceLanguageCode: _requiredString(json, 'sourceLanguageCode'),
      targetLanguageCode: _requiredString(json, 'targetLanguageCode'),
      paragraphs: List<TranslatedParagraph>.unmodifiable(paragraphs),
    );
  }
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];

  if (value is! String) {
    throw FormatException('$key가 문자열이 아닙니다.');
  }

  return value;
}

double? _optionalDouble(Object? value) =>
    value is num ? value.toDouble() : null;
