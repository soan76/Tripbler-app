import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/map/place_opening_hours.dart';
import 'package:tripbler/utils/map/opening_hours_labels.dart';

PlaceLocalTime _at(String time, {int day = 16, int offset = 0}) =>
    PlaceLocalTime(month: 12, day: day, time: time, dayOffset: offset);

void _expectLabels(PlaceOpeningHours hours, String summary, [String? detail]) {
  expect(OpeningHoursLabels.summary(hours), summary);
  expect(OpeningHoursLabels.detail(hours), detail);
}

void main() {
  test('영업 중: 종료 시각을 보이고 다음 날이면 날짜를 붙인다', () {
    _expectLabels(
      PlaceOpeningHours(
        status: OpeningStatus.open,
        nextCloseAt: _at('22:00'),
        lastCloseAt: _at('22:00'),
      ),
      '영업 중 · 22:00까지',
    );
    _expectLabels(
      PlaceOpeningHours(
        status: OpeningStatus.open,
        nextCloseAt: _at('02:00', day: 17, offset: 1),
        lastCloseAt: _at('02:00', day: 17, offset: 1),
      ),
      '영업 중 · 내일 02:00까지',
    );
  });

  test('영업 중이고 브레이크 타임이 있으면 다시 여는 시각과 마지막 종료를 덧붙인다', () {
    _expectLabels(
      PlaceOpeningHours(
        status: OpeningStatus.open,
        nextCloseAt: _at('15:00'),
        nextOpenAt: _at('17:00'),
        lastCloseAt: _at('02:00', day: 17, offset: 1),
      ),
      '영업 중 · 15:00까지',
      '브레이크 타임 뒤 17:00에 다시 열고 내일 02:00까지',
    );
    _expectLabels(
      PlaceOpeningHours(
        status: OpeningStatus.open,
        nextCloseAt: _at('15:00'),
        nextOpenAt: _at('17:00'),
      ),
      '영업 중 · 15:00까지',
      '브레이크 타임 뒤 17:00에 다시 열어요',
    );
  });

  test('마지막 종료를 모르면 말하지 않고, 종료 시각을 모르면 확인 불가로 쓴다', () {
    _expectLabels(
      PlaceOpeningHours(status: OpeningStatus.open, nextCloseAt: _at('15:00')),
      '영업 중 · 15:00까지',
    );
    _expectLabels(
      const PlaceOpeningHours(status: OpeningStatus.open),
      '영업 중 · 종료 시각 확인 불가',
    );
  });

  test('24시간 영업', () {
    _expectLabels(
      const PlaceOpeningHours(status: OpeningStatus.open24Hours),
      '24시간 영업',
    );
  });

  test('브레이크 타임', () {
    _expectLabels(
      PlaceOpeningHours(
        status: OpeningStatus.onBreak,
        nextOpenAt: _at('17:00'),
        lastCloseAt: _at('22:00'),
      ),
      '브레이크 타임 · 17:00에 다시 열어요',
      '오늘 영업은 22:00까지',
    );
    _expectLabels(
      PlaceOpeningHours(
        status: OpeningStatus.onBreak,
        nextOpenAt: _at('17:00'),
      ),
      '브레이크 타임 · 17:00에 다시 열어요',
    );
  });

  test('영업 종료: 오늘, 내일, 그 뒤 날짜를 구분한다', () {
    String label(PlaceLocalTime? nextOpen) => OpeningHoursLabels.summary(
      PlaceOpeningHours(status: OpeningStatus.closed, nextOpenAt: nextOpen),
    );

    expect(label(_at('11:00')), '영업 종료 · 오늘 11:00에 열어요');
    expect(label(_at('11:00', day: 17, offset: 1)), '영업 종료 · 내일 11:00에 열어요');
    expect(
      label(_at('11:00', day: 19, offset: 3)),
      '영업 종료 · 12월 19일 11:00에 열어요',
    );
    expect(label(null), '영업 종료 · 다시 여는 시각 확인 불가');
  });

  test('영업 여부를 모르면 확인 불가', () {
    _expectLabels(
      const PlaceOpeningHours(status: OpeningStatus.unknown),
      '영업시간 확인 불가',
    );
  });
}
