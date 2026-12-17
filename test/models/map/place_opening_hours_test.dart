import 'package:flutter_test/flutter_test.dart';
import 'package:tripbler/models/map/place_opening_hours.dart';
import 'package:tripbler/models/place_model.dart';

Map<String, dynamic> _place(Object? openingHours) => {
  'id': 'a',
  'name': '식당',
  'openNow': true,
  'openingHours': openingHours,
};

void main() {
  test('서버 응답의 영업시간을 읽는다', () {
    final hours = PlaceModel.fromJson(
      _place({
        'status': 'open',
        'timeZoneId': 'Asia/Tokyo',
        'nextCloseAt': {'date': '2026-12-16', 'time': '15:00', 'dayOffset': 0},
        'nextOpenAt': null,
        'lastCloseAt': {'date': '2026-12-17', 'time': '02:00', 'dayOffset': 1},
        'validForSeconds': 5400,
      }),
    ).openingHours!;

    expect(hours.status, OpeningStatus.open);
    expect(hours.nextCloseAt!.time, '15:00');
    expect(hours.nextOpenAt, isNull);
    expect(hours.lastCloseAt!.month, 12);
    expect(hours.lastCloseAt!.day, 17);
    expect(hours.lastCloseAt!.dayOffset, 1);
    expect(hours.validFor, const Duration(minutes: 90));
  });

  test('예전 서버처럼 값이 없으면 null이고 영업 여부는 그대로 읽는다', () {
    final withoutField = PlaceModel.fromJson(const {
      'id': 'a',
      'openNow': true,
    });

    expect(withoutField.openingHours, isNull);
    expect(withoutField.openNow, isTrue);
    expect(PlaceModel.fromJson(_place(null)).openingHours, isNull);
  });

  test('상태 값을 모두 구분하고 모르는 상태는 unknown으로 본다', () {
    expect(
      [
        'open',
        'open_24_hours',
        'on_break',
        'closed',
        'unknown',
        'new_status',
        null,
      ].map(OpeningStatus.fromJson),
      [
        OpeningStatus.open,
        OpeningStatus.open24Hours,
        OpeningStatus.onBreak,
        OpeningStatus.closed,
        OpeningStatus.unknown,
        OpeningStatus.unknown,
        OpeningStatus.unknown,
      ],
    );
  });

  test('형식이 다른 시각과 유효 시간은 모르는 값으로 둔다', () {
    for (final broken in [
      '15:00',
      {'date': '2026-12-16', 'time': '15:00'},
      {'date': '12/16', 'time': '15:00', 'dayOffset': 0},
      {'date': '2026-12-16', 'time': '3pm', 'dayOffset': 0},
    ]) {
      expect(PlaceLocalTime.tryParse(broken), isNull, reason: '$broken');
    }

    final hours = PlaceOpeningHours.tryParse(const {
      'status': 'open',
      'validForSeconds': -1,
    })!;
    expect(hours.validFor, isNull);
  });
}
