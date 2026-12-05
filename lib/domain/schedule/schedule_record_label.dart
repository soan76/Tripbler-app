import 'package:flutter/widgets.dart' show StringCharacters;

import '../../models/schedule/schedule_item.dart';

/// 서버 기록 이름(설계 5-5, backend/docs/schedule-backup-api.md 1-3 `label`).
///
/// 일정 하나면 `"<제목> · M/d"`, 여러 개면 `"<가장 이른 일정의 장소 이름(없으면 제목)> · M/d~M/d"`
/// (같은 날이면 날짜 하나). 서버가 거절하는 문자를 보내기 전에 정리하고, 60 코드 포인트
/// 안으로 글자(grapheme) 경계에서 잘라 저장이 이름 때문에 실패하지 않게 한다.
abstract final class ScheduleRecordLabel {
  /// 서버 `ScheduleBackupPolicy.MAX_LABEL_CODE_POINTS`와 같다.
  static const int maxCodePoints = 60;

  /// 정리한 뒤 보이는 글자가 없을 때의 이름.
  static const String fallback = '기록';

  static const String _ellipsis = '…';

  /// 글자 하나에 남기는 결합 문자 수.
  static const int _maxMarksPerCharacter = 2;

  static final RegExp _spaces = RegExp(r'\s+', unicode: true);
  static final RegExp _mark = RegExp(r'[\p{Mn}\p{Me}]', unicode: true);

  /// 서버가 "보이는 글자"로 보는 코드 포인트(공백·제어·서식·결합 표시·빈칸 채움 문자 밖).
  static final RegExp _visible = RegExp(
    r'[^\s\p{Z}\p{Cc}\p{Cf}\p{Mn}\p{Me}ᅟᅠㅤﾠ⠀]',
    unicode: true,
  );

  static String of(List<ScheduleItem> items) {
    if (items.isEmpty) return fallback;
    var first = items.first;
    var last = items.first;
    for (final item in items.skip(1)) {
      if (item.startsAt.isBefore(first.startsAt)) first = item;
      if (item.startsAt.isAfter(last.startsAt)) last = item;
    }

    var name = '';
    if (items.length > 1) name = _sanitize(first.place?.name ?? '');
    if (name.isEmpty) name = _sanitize(first.title);
    if (name.isEmpty) return fallback;

    final suffix = ' · ${_dateRange(first.startsAt, last.startsAt)}';
    final budget = maxCodePoints - suffix.runes.length;
    return '${_fit(name, budget)}$suffix';
  }

  static String _dateRange(DateTime from, DateTime to) {
    String date(DateTime d) => '${d.month}/${d.day}';
    final sameDay =
        from.year == to.year && from.month == to.month && from.day == to.day;
    return sameDay ? date(from) : '${date(from)}~${date(to)}';
  }

  /// [name]이 [budget] 코드 포인트를 넘으면 글자 경계에서 잘라 `…`을 붙인다(`…` 포함).
  static String _fit(String name, int budget) {
    if (name.runes.length <= budget) return name;
    final kept = StringBuffer();
    var used = 0;
    for (final character in name.characters) {
      final size = character.runes.length;
      if (used + size > budget - _ellipsis.length) break;
      kept.write(character);
      used += size;
    }
    return '${kept.toString().trimRight()}$_ellipsis';
  }

  /// 제어 문자(Cc)·줄·문단 구분 문자는 공백으로, 연속 공백은 하나로 바꾸고, 짝 없는
  /// 서로게이트는 지우고, 결합 문자는 글자마다 [_maxMarksPerCharacter]개까지 남긴다.
  /// 보이는 글자가 없으면 빈 문자열.
  static String _sanitize(String raw) {
    final codes = raw.codeUnits;
    final buffer = StringBuffer();
    for (var i = 0; i < codes.length; i++) {
      final unit = codes[i];
      if (_isHighSurrogate(unit)) {
        if (i + 1 < codes.length && _isLowSurrogate(codes[i + 1])) {
          buffer.writeCharCode(
            0x10000 + ((unit - 0xD800) << 10) + (codes[i + 1] - 0xDC00),
          );
          i++;
        }
        continue;
      }
      if (_isLowSurrogate(unit)) continue;
      final isBreaking =
          unit < 0x20 ||
          (unit >= 0x7F && unit <= 0x9F) ||
          unit == 0x2028 ||
          unit == 0x2029;
      buffer.writeCharCode(isBreaking ? 0x20 : unit);
    }
    final spaced = buffer.toString().replaceAll(_spaces, ' ').trim();

    final limited = StringBuffer();
    for (final character in spaced.characters) {
      var marks = 0;
      for (final rune in character.runes) {
        final text = String.fromCharCode(rune);
        if (_mark.hasMatch(text) && ++marks > _maxMarksPerCharacter) continue;
        limited.write(text);
      }
    }
    final result = limited.toString();
    return _visible.hasMatch(result) ? result : '';
  }

  static bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;
  static bool _isLowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;
}
