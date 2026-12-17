import '../../models/map/place_opening_hours.dart';

/// 영업시간 표시 문구. 기준은 `backend/docs/places-api/opening-hours.md`의 "앱 표시"다.
abstract final class OpeningHoursLabels {
  static const String unknown = '영업시간 확인 불가';

  /// 영업 상태와 가장 가까운 시각("영업 중 · 22:00까지").
  static String summary(PlaceOpeningHours hours) {
    final nextClose = hours.nextCloseAt;
    final nextOpen = hours.nextOpenAt;

    return switch (hours.status) {
      OpeningStatus.open =>
        nextClose == null
            ? '영업 중 · 종료 시각 확인 불가'
            : '영업 중 · ${_time(nextClose)}까지',
      OpeningStatus.open24Hours => '24시간 영업',
      OpeningStatus.onBreak =>
        nextOpen == null
            ? '브레이크 타임 · 다시 여는 시각 확인 불가'
            : '브레이크 타임 · ${_time(nextOpen)}에 다시 열어요',
      OpeningStatus.closed =>
        nextOpen == null
            ? '영업 종료 · 다시 여는 시각 확인 불가'
            : '영업 종료 · ${nextOpen.dayOffset == 0 ? '오늘 ' : ''}'
                  '${_time(nextOpen)}에 열어요',
      OpeningStatus.unknown => unknown,
    };
  }

  /// 브레이크 타임이 있는 날의 덧붙임. 덧붙일 내용이 없으면 null이다.
  /// 마지막 종료 시각을 모르면 그 부분은 말하지 않는다.
  static String? detail(PlaceOpeningHours hours) {
    final nextOpen = hours.nextOpenAt;
    final lastClose = hours.lastCloseAt;

    return switch (hours.status) {
      OpeningStatus.open when nextOpen != null =>
        lastClose == null
            ? '브레이크 타임 뒤 ${_time(nextOpen)}에 다시 열어요'
            : '브레이크 타임 뒤 ${_time(nextOpen)}에 다시 열고 ${_time(lastClose)}까지',
      OpeningStatus.onBreak when lastClose != null =>
        '오늘 영업은 ${_time(lastClose)}까지',
      _ => null,
    };
  }

  /// 오늘이면 시각만, 아니면 날짜를 함께 쓴다.
  static String _time(PlaceLocalTime value) => switch (value.dayOffset) {
    0 => value.time,
    1 => '내일 ${value.time}',
    _ => '${value.month}월 ${value.day}일 ${value.time}',
  };
}
