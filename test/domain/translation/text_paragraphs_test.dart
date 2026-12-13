import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/translation/text_paragraphs.dart';

// 인식한 줄을 번역 단위(문단·항목)로 나누기(순수 계산).
void main() {
  RecognizedTextLine line(
    String text,
    double top, {
    double left = 10,
    double width = 200,
    double height = 20,
    int block = 0,
  }) =>
      (text: text, box: Rect.fromLTWH(left, top, width, height), block: block);

  group('buildTextParagraphs', () {
    test('같은 덩어리에서 줄이 차서 넘어간 본문 줄은 문단 하나로 묶는다', () {
      final units = buildTextParagraphs([
        line('Please keep your ticket until', 100),
        line('you leave the station.', 124, width: 150),
      ]);

      expect(units, hasLength(1));
      expect(
        units.single.text,
        'Please keep your ticket until you leave the station.',
      );
      expect(units.single.lineCount, 2);
      expect(units.single.box, const Rect.fromLTRB(10, 100, 210, 144));
    });

    test('일본어·중국어 줄은 공백 없이 잇는다', () {
      final units = buildTextParagraphs([
        line('ご来店ありがとうございます。また', 100),
        line('のお越しをお待ちしております。', 124),
      ]);
      expect(units.single.text, 'ご来店ありがとうございます。またのお越しをお待ちしております。');
    });

    test('선택지·목록 표시와 가격이 붙은 짧은 줄은 따로 둔다', () {
      final units = buildTextParagraphs([
        line('Which of the following is true about', 100),
        line('(A) The store opens at nine', 124),
        line('B. It is closed on Sundays', 148),
        line('1. Coffee', 172),
        line('Ramen ¥980', 196),
      ]);
      expect(units.map((unit) => unit.text), [
        'Which of the following is true about',
        '(A) The store opens at nine',
        'B. It is closed on Sundays',
        '1. Coffee',
        'Ramen ¥980',
      ]);
    });

    test('짧은 메뉴 이름, 다른 덩어리, 크게 떨어진 줄은 묶지 않는다', () {
      final units = buildTextParagraphs([
        line('Coffee', 100, width: 60),
        line('Tea', 124, width: 40),
        line('Please keep your ticket until', 200, block: 1),
        line('you leave the station.', 224, block: 2),
        line('This line is long enough to join', 300, block: 3),
        line('but it is far below.', 400, block: 3),
      ]);
      expect(units, hasLength(6));
    });

    test('가격이 같은 높이에 있는 메뉴 줄은 길어도 묶지 않는다', () {
      const lines = [
        (
          text: 'REAL COCONUT JUICE WITH PULP',
          box: Rect.fromLTWH(10, 100, 200, 20),
          block: 0,
        ),
        (
          text: 'ORANGE BIANCO WITH SODA WATER',
          box: Rect.fromLTWH(10, 124, 200, 20),
          block: 0,
        ),
      ];
      expect(buildTextParagraphs(lines), hasLength(1));
      final units = buildTextParagraphs(
        lines,
        priceBoxes: const [
          Rect.fromLTWH(260, 100, 40, 20),
          Rect.fromLTWH(260, 124, 40, 20),
        ],
      );
      expect(units.map((unit) => unit.text), [
        'REAL COCONUT JUICE WITH PULP',
        'ORANGE BIANCO WITH SODA WATER',
      ]);
    });

    test('두 열이 한 덩어리로 섞여 와도 같은 열에서 이어지는 안내문만 묶는다', () {
      final units = buildTextParagraphs([
        line('Please keep your ticket until', 100, width: 180),
        line('Our shop is closed on every', 100, left: 220, width: 170),
        line('you leave the station.', 124, width: 150),
        line('Monday and public holidays.', 124, left: 220, width: 170),
      ]);
      expect(units.map((unit) => unit.text), [
        'Please keep your ticket until you leave the station.',
        'Our shop is closed on every Monday and public holidays.',
      ]);
    });

    test('2열 메뉴판: 오른쪽 열 가격은 왼쪽 열 안내문을 쪼개지 않고, 가까운 가격이 있는 메뉴 줄은 항목으로 둔다', () {
      final units = buildTextParagraphs(
        [
          line('Please keep your ticket until', 100, width: 180),
          line('you leave the station.', 124, width: 150),
          // 거리는 보지 않으므로, 사이에 있는 오른쪽 열 줄로 다른 열의 가격임을 가려야 한다.
          line(
            'REAL COCONUT JUICE WITH PULP',
            100,
            left: 200,
            width: 80,
            block: 1,
          ),
          line(
            'ORANGE BIANCO WITH SODA WATER',
            124,
            left: 200,
            width: 80,
            block: 1,
          ),
        ],
        priceBoxes: const [
          Rect.fromLTWH(290, 100, 40, 20),
          Rect.fromLTWH(290, 124, 40, 20),
        ],
      );
      expect(units.map((unit) => unit.text), [
        'Please keep your ticket until you leave the station.',
        'REAL COCONUT JUICE WITH PULP',
        'ORANGE BIANCO WITH SODA WATER',
      ]);
    });

    test('폭이 넓은 메뉴판에서 이름과 멀리 떨어진 가격도 그 줄의 가격으로 본다', () {
      // 이름 줄 끝에서 가격까지 줄 높이의 20배가 넘게 떨어져 있지만, 사이에 다른 줄이 없다.
      final units = buildTextParagraphs(
        [
          line('REAL COCONUT JUICE WITH PULP', 100),
          line('ORANGE BIANCO WITH SODA WATER', 124),
        ],
        priceBoxes: const [
          Rect.fromLTWH(700, 100, 40, 20),
          Rect.fromLTWH(700, 124, 40, 20),
        ],
      );
      expect(units.map((unit) => unit.text), [
        'REAL COCONUT JUICE WITH PULP',
        'ORANGE BIANCO WITH SODA WATER',
      ]);
    });

    test('영어 줄 끝의 하이픈은 지우고 붙인다', () {
      expect(
        joinRecognizedLines(['This is infor-', 'mation.']),
        'This is information.',
      );
    });
  });
}
