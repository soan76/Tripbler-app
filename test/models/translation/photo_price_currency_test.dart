import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/translation/photo_translation_result.dart';
import 'package:tripbler/widgets/translation/photo/paragraph_detail_sheet.dart';

// 가격 통화: 원문에 적힌 통화(확인)와 원문 언어로 짐작한 통화(추정)를 나눈다.
void main() {
  PhotoPrice price(
    String text, {
    double? amount,
    String? currency,
    bool explicit = false,
    bool confirmed = false,
  }) => PhotoPrice(
    text: text,
    amount: amount,
    currency: currency,
    confirmed: confirmed,
    currencyExplicit: explicit,
  );

  String shown(PhotoPrice value, String language) =>
      ParagraphDetailSheet.priceText(value, language);

  test('원문에 적힌 USD·JPY는 확인된 통화로 보인다', () {
    final usd = price(
      'USD 4.0',
      amount: 4,
      currency: 'USD',
      explicit: true,
      confirmed: true,
    );
    final jpy = price(
      '500円',
      amount: 500,
      currency: 'JPY',
      explicit: true,
      confirmed: true,
    );

    expect(usd.currencyFor('en'), (code: 'USD', estimated: false));
    expect(shown(usd, 'en'), '4달러 (USD)');
    expect(shown(jpy, 'ja'), '500엔 (JPY)');
    // 원문 언어와 상관없이 적힌 통화를 쓴다.
    expect(shown(jpy, 'en'), '500엔 (JPY)');
  });

  test('통화가 없으면 영어는 USD, 일본어는 JPY로 추정한다', () {
    expect(price('4.0', amount: 4).currencyFor('en'), (
      code: 'USD',
      estimated: true,
    ));
    expect(shown(price('4.0', amount: 4), 'en'), '4달러 (USD 추정)');
    expect(shown(price('500', amount: 500), 'ja'), '500엔 (JPY 추정)');
    expect(shown(price('4.50', amount: 4.5), 'en-US'), '4.5달러 (USD 추정)');
    expect(shown(price('1,080', amount: 1080), 'ja'), '1,080엔 (JPY 추정)');
  });

  test(r'$·¥ 기호만 있으면 확정하지 않고 언어로 추정한다', () {
    // 서버가 AI 통화(USD)를 넘겨도 원문에 적힌 통화가 아니면 확인된 통화로 보이지 않는다.
    final dollar = price(r'$4.0', amount: 4, currency: 'USD');
    final yen = price('¥500', amount: 500, currency: 'JPY');

    expect(shown(dollar, 'en'), '4달러 (USD 추정)');
    expect(shown(yen, 'ja'), '500엔 (JPY 추정)');
    // 영어·일본어 밖이면 원문 표기 그대로 둔다(중국어 ¥는 위안일 수 있다).
    expect(shown(price('¥38', amount: 38, currency: 'CNY'), 'zh'), '¥38');
  });

  test('용량·시간과 영어·일본어 밖의 언어에는 통화를 붙이지 않는다', () {
    expect(price('8 OZ', amount: 8).currencyFor('en'), isNull);
    expect(shown(price('8 OZ', amount: 8), 'en'), '8 OZ');
    expect(shown(price('7:00', amount: 7), 'en'), '7:00');
    expect(shown(price('500ml', amount: 500), 'ja'), '500ml');
    expect(shown(price('4.0', amount: 4), 'fr'), '4.0');
    expect(shown(price('4.0', amount: 4), 'auto'), '4.0');
  });

  test('금액을 읽지 못했으면 통화를 붙이지 않는다', () {
    expect(price('4.?', currency: 'USD').currencyFor('en'), isNull);
    expect(shown(price('4.?'), 'en'), '4.?');
  });

  test('불확실한 금액이라도 원문에 적힌 통화는 보이고 확정하지 않는다', () {
    final uncertain = price(
      '500円',
      amount: 500,
      currency: 'JPY',
      explicit: true,
    );

    expect(uncertain.confirmed, isFalse);
    expect(shown(uncertain, 'ja'), '500엔 (JPY)');
  });

  test(r'$·¥ 기호가 언어 추정과 어긋나면 추정하지 않는다', () {
    expect(price('¥500', amount: 500).currencyFor('en'), isNull);
    expect(shown(price('¥500', amount: 500), 'en'), '¥500');
    expect(price('￥500', amount: 500).currencyFor('en'), isNull);
    expect(price(r'$4.0', amount: 4).currencyFor('ja'), isNull);
    expect(shown(price(r'$4.0', amount: 4), 'ja'), r'$4.0');
    // 기호와 언어가 맞으면 추정한다.
    expect(price('￥500', amount: 500).currencyFor('ja'), (
      code: 'JPY',
      estimated: true,
    ));
  });

  test('퍼센트·부호·괄호·시각·단위가 붙은 숫자는 추정하지 않는다', () {
    for (final text in [
      '50%',
      '-100',
      '−100',
      '+150',
      '(4.0)',
      '10:30',
      '8 OZ',
      '500ml',
      '4.505',
      '1,2345',
    ]) {
      expect(price(text, amount: 4).currencyFor('en'), isNull, reason: text);
    }
    expect(price('1,080', amount: 1080).currencyFor('ja'), (
      code: 'JPY',
      estimated: true,
    ));
    expect(price(r'$ 12.50', amount: 12.5).currencyFor('en'), (
      code: 'USD',
      estimated: true,
    ));
  });

  test('currencyExplicit가 없는 예전 응답은 확정된 통화를 명시 통화로 본다', () {
    final oldConfirmed = PhotoPrice.fromJson({
      'text': '500円',
      'amount': 500,
      'currency': 'JPY',
      'confirmed': true,
      'krwAmount': 4645,
    });
    final oldUnconfirmed = PhotoPrice.fromJson({
      'text': '500',
      'amount': 500,
      'currency': 'JPY',
      'confirmed': false,
    });
    final newFalse = PhotoPrice.fromJson({
      'text': r'$4.0',
      'amount': 4.0,
      'currency': 'USD',
      'confirmed': true,
      'currencyExplicit': false,
    });

    expect(oldConfirmed.currencyExplicit, isTrue);
    // 영어 원문이어도 서버가 확정한 JPY를 그대로 보인다(환산 통화와 표시 통화가 같다).
    expect(shown(oldConfirmed, 'en'), '500엔 (JPY)');
    expect(oldUnconfirmed.currencyExplicit, isFalse);
    // 키가 있으면 그 값을 쓴다.
    expect(newFalse.currencyExplicit, isFalse);
  });

  test('응답의 currencyExplicit를 읽는다(없고 확정도 아니면 false)', () {
    final explicit = PhotoPrice.fromJson({
      'text': 'USD 4.0',
      'amount': 4.0,
      'currency': 'USD',
      'confirmed': true,
      'currencyExplicit': true,
    });
    final missing = PhotoPrice.fromJson({
      'text': r'$4.0',
      'amount': 4.0,
      'currency': 'USD',
      'confirmed': false,
    });

    expect(explicit.currencyExplicit, isTrue);
    expect(missing.currencyExplicit, isFalse);
  });
}
