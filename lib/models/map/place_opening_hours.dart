/// 장소의 영업 상태. 서버가 보내는 값과 뜻은 `backend/docs/places-api/opening-hours.md`.
enum OpeningStatus {
  open,
  open24Hours,
  onBreak,
  closed,
  unknown;

  /// 모르는 값은 [unknown]으로 본다.
  static OpeningStatus fromJson(Object? value) => switch (value) {
    'open' => open,
    'open_24_hours' => open24Hours,
    'on_break' => onBreak,
    'closed' => closed,
    _ => unknown,
  };
}

/// 장소 현지 시간으로 적은 시각. 기기 시간대로 바꾸지 않고 그대로 보여준다.
class PlaceLocalTime {
  const PlaceLocalTime({
    required this.month,
    required this.day,
    required this.time,
    required this.dayOffset,
  });

  final int month;
  final int day;

  /// `HH:mm`
  final String time;

  /// 서버가 응답할 때의 장소 현지 날짜와의 차이. 0은 오늘, 1은 내일이다.
  final int dayOffset;

  static final RegExp _date = RegExp(r'^\d{4}-(\d{2})-(\d{2})$');
  static final RegExp _time = RegExp(r'^\d{2}:\d{2}$');

  /// 값이 빠졌거나 형식이 다르면 null(모르는 시각)이다.
  static PlaceLocalTime? tryParse(Object? json) {
    if (json is! Map) {
      return null;
    }

    final date = json['date'];
    final time = json['time'];
    final dayOffset = json['dayOffset'];
    final dateMatch = date is String ? _date.firstMatch(date) : null;

    if (dateMatch == null ||
        time is! String ||
        !_time.hasMatch(time) ||
        dayOffset is! int) {
      return null;
    }

    return PlaceLocalTime(
      month: int.parse(dateMatch.group(1)!),
      day: int.parse(dateMatch.group(2)!),
      time: time,
      dayOffset: dayOffset,
    );
  }
}

/// 장소 상세의 영업시간. 서버가 장소 현지 시간으로 계산한 값이며 앱은 다시 계산하지
/// 않는다. 모르는 시각은 null이다.
class PlaceOpeningHours {
  const PlaceOpeningHours({
    required this.status,
    this.nextCloseAt,
    this.nextOpenAt,
    this.lastCloseAt,
    this.validFor,
  });

  final OpeningStatus status;

  /// 지금 영업 구간이 끝나는 시각.
  final PlaceLocalTime? nextCloseAt;

  /// 다음에 여는 시각. 영업 중이면 브레이크 타임 뒤 다시 여는 시각이다.
  final PlaceLocalTime? nextOpenAt;

  /// 오늘 영업의 마지막 종료 시각.
  final PlaceLocalTime? lastCloseAt;

  /// 받은 때부터 이 값을 그대로 써도 되는 시간. 서버가 계산하지 못했으면 null이다.
  final Duration? validFor;

  /// 예전 서버 응답처럼 값이 없으면 null이다.
  static PlaceOpeningHours? tryParse(Object? json) {
    if (json is! Map) {
      return null;
    }

    final validForSeconds = json['validForSeconds'];

    return PlaceOpeningHours(
      status: OpeningStatus.fromJson(json['status']),
      nextCloseAt: PlaceLocalTime.tryParse(json['nextCloseAt']),
      nextOpenAt: PlaceLocalTime.tryParse(json['nextOpenAt']),
      lastCloseAt: PlaceLocalTime.tryParse(json['lastCloseAt']),
      validFor: validForSeconds is int && validForSeconds >= 0
          ? Duration(seconds: validForSeconds)
          : null,
    );
  }
}
