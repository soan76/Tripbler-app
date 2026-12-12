import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/translation/text_paragraphs.dart';

void main() {
  test('메뉴 이름과 가격을 실제 OCR 좌표로 나눈다', () {
    const name = Rect.fromLTWH(0, 0, 90, 20);
    const price = Rect.fromLTWH(120, 0, 55, 20);
    final parts = splitTrailingPrice(
      (
        text: 'Chicken Soup \$12.50',
        box: name.expandToInclude(price),
        block: 0,
      ),
      [(text: 'Chicken Soup', box: name), (text: '\$12.50', box: price)],
    );
    expect(parts, [
      (text: 'Chicken Soup', box: name, block: 0),
      (text: '\$12.50', box: price, block: 0),
    ]);
  });

  test('수량과 단위, 숫자가 들어간 이름은 번역 대상으로 유지한다', () {
    expect(isStandalonePrice('2 pieces'), isFalse);
    expect(isStandalonePrice('7UP'), isFalse);
    expect(isStandalonePrice('￥１，２００'), isTrue);
  });

  test('OCR이 숫자 옆에서 잘못 읽은 가격도 가격으로 본다', () {
    for (final text in ['4:0', '4.O', 'l.0', '6.o', r'$4.O']) {
      expect(isStandalonePrice(text), isTrue, reason: text);
    }
    for (final text in ['7:00', '10:30', '8 OZ', '7UP', 'OPEN', 'I am']) {
      expect(isStandalonePrice(text), isFalse, reason: text);
    }
  });

  test('메뉴 이름과 멀리 떨어진 가격 열은 잘못 읽은 가격이어도 나눈다', () {
    const name = (text: 'AMERICANO', box: Rect.fromLTWH(100, 300, 300, 40));
    const price = (text: '4:0', box: Rect.fromLTWH(600, 300, 60, 40));
    final parts = splitTrailingPrice(
      (
        text: 'AMERICANO 4:0',
        box: const Rect.fromLTWH(100, 300, 560, 40),
        block: 0,
      ),
      [name, price],
    );

    expect(parts.map((part) => part.text), ['AMERICANO', '4:0']);
    expect(parts.first.box, name.box);
    expect(isStandalonePrice(parts.last.text), isTrue);
  });

  test('가격이 아니어도 크게 벌어진 열은 나누고, 가까운 낱말은 나누지 않는다', () {
    final far = splitTrailingPrice(
      (
        text: 'Coffee Market price',
        box: const Rect.fromLTWH(0, 0, 400, 20),
        block: 0,
      ),
      [
        (text: 'Coffee', box: const Rect.fromLTWH(0, 0, 80, 20)),
        (text: 'Market', box: const Rect.fromLTWH(250, 0, 70, 20)),
        (text: 'price', box: const Rect.fromLTWH(326, 0, 74, 20)),
      ],
    );
    expect(far.map((part) => part.text), ['Coffee', 'Market price']);

    final near = splitTrailingPrice(
      (text: 'CAFE LATTE', box: const Rect.fromLTWH(0, 0, 130, 20), block: 0),
      [
        (text: 'CAFE', box: const Rect.fromLTWH(0, 0, 55, 20)),
        (text: 'LATTE', box: const Rect.fromLTWH(65, 0, 65, 20)),
      ],
    );
    expect(near.map((part) => part.text), ['CAFE LATTE']);
  });

  test('글자 단위 일본어 요소를 나눠도 조각 안에 공백을 넣지 않고, 영어는 공백을 유지한다', () {
    final japanese = splitTrailingPrice(
      (text: 'ご来店 ¥500', box: const Rect.fromLTWH(0, 0, 400, 20), block: 0),
      [
        (text: 'ご', box: const Rect.fromLTWH(0, 0, 20, 20)),
        (text: '来', box: const Rect.fromLTWH(20, 0, 20, 20)),
        (text: '店', box: const Rect.fromLTWH(40, 0, 20, 20)),
        (text: '¥500', box: const Rect.fromLTWH(340, 0, 60, 20)),
      ],
    );
    expect(japanese.map((part) => part.text), ['ご来店', '¥500']);

    final noGap = splitTrailingPrice(
      (text: 'ご来店¥500', box: const Rect.fromLTWH(0, 0, 120, 20), block: 0),
      [
        (text: 'ご', box: const Rect.fromLTWH(0, 0, 20, 20)),
        (text: '来', box: const Rect.fromLTWH(20, 0, 20, 20)),
        (text: '店', box: const Rect.fromLTWH(40, 0, 20, 20)),
        (text: '¥500', box: const Rect.fromLTWH(62, 0, 58, 20)),
      ],
    );
    expect(noGap.map((part) => part.text), ['ご来店', '¥500']);

    final english = splitTrailingPrice(
      (
        text: 'Hot Cafe Latte 4.50',
        box: const Rect.fromLTWH(0, 0, 400, 20),
        block: 0,
      ),
      [
        (text: 'Hot', box: const Rect.fromLTWH(0, 0, 40, 20)),
        (text: 'Cafe', box: const Rect.fromLTWH(46, 0, 50, 20)),
        (text: 'Latte', box: const Rect.fromLTWH(102, 0, 60, 20)),
        (text: '4.50', box: const Rect.fromLTWH(340, 0, 60, 20)),
      ],
    );
    expect(english.map((part) => part.text), ['Hot Cafe Latte', '4.50']);
  });
}
