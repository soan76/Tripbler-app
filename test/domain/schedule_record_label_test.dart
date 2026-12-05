import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/domain/schedule/schedule_record_label.dart';
import 'package:tripbler/models/schedule/schedule_item.dart';

import '../helpers/memory_schedule_storage.dart';

// 서버 기록 이름(설계 5-5): 첫 일정의 장소(없으면 제목) + 기간. 서버가 거절하는 문자를 정리하고
// 60 코드 포인트 안으로 자른다.

void main() {
  ScheduleItem at(
    String id,
    DateTime startsAt, {
    String? title,
    String? place,
  }) => scheduleItem(
    id,
    startsAt: startsAt,
    title: title,
    place: place == null ? null : ScheduledPlace(name: place),
  );

  int codePoints(String s) => s.runes.length;

  test('일정 하나면 제목과 날짜', () {
    expect(
      ScheduleRecordLabel.of([
        at('a', DateTime(2026, 3, 2, 9), title: '센소지', place: '도쿄'),
      ]),
      '센소지 · 3/2',
    );
  });

  test('같은 날 여러 개면 날짜 하나', () {
    expect(
      ScheduleRecordLabel.of([
        at('b', DateTime(2026, 3, 2, 18), title: '저녁', place: '도톤보리'),
        at('a', DateTime(2026, 3, 2, 9), title: '공항', place: '간사이 공항'),
      ]),
      '간사이 공항 · 3/2',
    );
  });

  test('여러 날이면 가장 이른 일정의 장소와 기간', () {
    expect(
      ScheduleRecordLabel.of([
        at('c', DateTime(2026, 3, 5, 10), title: '귀국', place: '공항'),
        at('a', DateTime(2026, 3, 2, 9), title: '도착', place: '오사카'),
        at('b', DateTime(2026, 3, 3, 9), title: '교토'),
      ]),
      '오사카 · 3/2~3/5',
    );
  });

  test('가장 이른 일정에 장소가 없으면 그 제목', () {
    expect(
      ScheduleRecordLabel.of([
        at('b', DateTime(2026, 12, 31, 9), title: '둘째', place: '서울'),
        at('a', DateTime(2026, 12, 30, 9), title: '첫째'),
      ]),
      '첫째 · 12/30~12/31',
    );
  });

  test('긴 제목은 60 코드 포인트 안으로 자르고 …을 붙이며 날짜는 남긴다', () {
    final title = '가' * 61;
    final label = ScheduleRecordLabel.of([
      at('a', DateTime(2026, 3, 2, 9), title: title),
    ]);

    expect(codePoints(label), lessThanOrEqualTo(60));
    expect(label, endsWith('… · 3/2'));
    expect(label, startsWith('가가가'));
  });

  test('이모지가 많은 제목도 글자 중간에서 자르지 않는다', () {
    // 가족 이모지(ZWJ 묶음, 코드 포인트 5개)와 깃발(2개)을 섞는다.
    const family = '👨‍👩‍👧';
    const flag = '🇰🇷';
    final title = List.filled(20, '$family$flag').join();
    final label = ScheduleRecordLabel.of([
      at('a', DateTime(2026, 3, 2, 9), title: title),
    ]);

    expect(codePoints(label), lessThanOrEqualTo(60));
    final name = label.substring(0, label.indexOf('…'));
    // 잘린 앞부분은 온전한 묶음만으로 되어 있다.
    expect(name.replaceAll(family, '').replaceAll(flag, ''), isEmpty);
    expect(name, isNotEmpty);
  });

  test('줄바꿈·탭·줄 구분 문자는 공백 하나로 바꾼다', () {
    expect(
      ScheduleRecordLabel.of([
        at('a', DateTime(2026, 3, 2, 9), title: '오사카\n\t 성 투어\r\n'),
      ]),
      '오사카 성 투어 · 3/2',
    );
  });

  test('짝 없는 서로게이트는 지운다', () {
    expect(
      ScheduleRecordLabel.of([
        at('a', DateTime(2026, 3, 2, 9), title: '교\uD800토\uDC00'),
      ]),
      '교토 · 3/2',
    );
  });

  test('결합 문자는 글자 하나에 2개까지만 남긴다', () {
    final label = ScheduleRecordLabel.of([
      at('a', DateTime(2026, 3, 2, 9), title: 'a${'́' * 59}b'),
    ]);

    expect(label, 'á́b · 3/2');
  });

  test('보이는 글자가 없으면 "기록"', () {
    expect(
      ScheduleRecordLabel.of([
        at('a', DateTime(2026, 3, 2, 9), title: '\u0000\u0007\n\t'),
      ]),
      '기록',
    );
    expect(
      ScheduleRecordLabel.of([at('a', DateTime(2026, 3, 2, 9), title: '​ㅤ ')]),
      '기록',
    );
  });

  test('일정이 없으면 "기록"', () {
    expect(ScheduleRecordLabel.of(const []), '기록');
  });
}
