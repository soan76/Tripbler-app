import 'dart:math' as math;
import 'dart:ui' show Rect;

// OCR로 인식한 줄을 번역 단위(문단·항목)로 나누는 순수 계산.
//
// - 본문은 같은 글 덩어리(ML Kit TextBlock) 안에서 이어지는 줄을 문단 하나로 묶는다.
// - 선택지·목록 표시(`(A)`, `A.`, `1.`, `•`)로 시작하는 줄과 가격·숫자가 붙은 짧은 줄은 줄마다 따로 둔다.
//
// 실시간 번역(제거됨)에서 쓰던 코드로, 찍은 사진의 문단별 원문·좌표 추출에 쓰려고 남겨 두었다.
// 아직 앱에서 부르는 곳은 없다.

/// 인식한 줄 하나. [block]은 같은 글 덩어리 번호(같으면 문단으로 묶을 수 있다).
typedef RecognizedTextLine = ({String text, Rect box, int block});

final _standalonePrice = RegExp(
  r'^[\s+\-−(]*[\$¥￥€£₩＄]?\s*[0-9０-９]+(?:[.,，．][0-9０-９]+)*\s*(?:[%％円元원]|USD|JPY|CNY|KRW|EUR|GBP)?[)\s]*$',
  caseSensitive: false,
);

// OCR이 숫자 옆에서 잘못 읽는 글자(`4.O`, `l.0`, `4:0`). 숫자에 붙은 경우만 숫자로 본다(`8 OZ`, `7UP`은 그대로).
final _confusedZero = RegExp(r'(?<=[0-9][.,]?)[Oo]|[Oo](?=[.,]?[0-9])');
final _confusedOne = RegExp(r'(?<=[0-9][.,]?)[lI|]|[lI|](?=[.,]?[0-9])');
// 한 자리 숫자 사이의 `:`는 소수점으로 본다(`4:0`). 시각(`7:00`)은 그대로 둔다.
final _confusedDecimal = RegExp(r'(?<![0-9])([0-9]):([0-9])(?![0-9])');

/// 가격·숫자만 있는 줄인지. OCR이 숫자 옆에서 잘못 읽은 글자(`4.O`, `l.0`, `4:0`)도 가격으로 본다.
bool isStandalonePrice(String text) =>
    _standalonePrice.hasMatch(text) ||
    _standalonePrice.hasMatch(
      text
          .replaceAll(_confusedZero, '0')
          .replaceAll(_confusedOne, '1')
          .replaceAllMapped(_confusedDecimal, (m) => '${m[1]}.${m[2]}'),
    );

// 한 줄 안에서 요소 사이가 줄 높이의 이 배수보다 벌어지면 다른 열(메뉴 이름과 가격 열 등)로 본다.
const double _columnGapFactor = 1.5;

/// OCR 요소 좌표로 줄 끝의 가격을 떼어 내고, 크게 벌어진 열 사이를 나눈다.
List<RecognizedTextLine> splitTrailingPrice(
  RecognizedTextLine line,
  List<({String text, Rect box})> elements,
) {
  if (isStandalonePrice(line.text) || elements.length < 2) return [line];
  final offsets = _elementOffsets(line.text, elements);
  // 요소 [start]부터 [end] 앞까지의 글자. 원래 줄에서 잘라 내 요소 사이 공백 여부를 그대로 둔다(일본어·중국어
  // 글자 요소 사이에 공백을 넣지 않는다). 요소를 줄에서 찾지 못하면 공백으로 잇는다.
  String textOf(int start, int end) => offsets == null
      ? elements.sublist(start, end).map((part) => part.text).join(' ')
      : line.text
            .substring(
              offsets[start],
              offsets[end - 1] + elements[end - 1].text.length,
            )
            .trim();
  Rect bounds(Iterable<({String text, Rect box})> parts) =>
      parts.map((part) => part.box).reduce((a, b) => a.expandToInclude(b));
  final gapIndex = _widestColumnGap(line, elements);
  if (gapIndex != null) {
    return [
      for (final (start, end) in [(0, gapIndex), (gapIndex, elements.length)])
        ...splitTrailingPrice((
          text: textOf(start, end),
          box: bounds(elements.sublist(start, end)),
          block: line.block,
        ), elements.sublist(start, end)),
    ];
  }
  for (var index = 1; index < elements.length; index++) {
    final suffix = elements.skip(index).map((part) => part.text).join(' ');
    if (!isStandalonePrice(suffix)) continue;
    return [
      (
        text: textOf(0, index),
        box: bounds(elements.take(index)),
        block: line.block,
      ),
      (
        text: textOf(index, elements.length),
        box: bounds(elements.skip(index)),
        block: line.block,
      ),
    ];
  }
  return [line];
}

/// [elements]가 [text]에서 차례로 놓인 시작 위치. 찾지 못한 요소가 있으면 null.
List<int>? _elementOffsets(
  String text,
  List<({String text, Rect box})> elements,
) {
  final offsets = <int>[];
  var cursor = 0;
  for (final element in elements) {
    final index = text.indexOf(element.text, cursor);
    if (index < 0) return null;
    offsets.add(index);
    cursor = index + element.text.length;
  }
  return offsets;
}

/// 요소 사이가 [_columnGapFactor]×줄 높이보다 넓게 벌어진 가장 넓은 자리(뒤쪽 요소의 순번). 없으면 null.
int? _widestColumnGap(
  RecognizedTextLine line,
  List<({String text, Rect box})> elements,
) {
  int? index;
  var widest = line.box.height * _columnGapFactor;
  for (var i = 1; i < elements.length; i++) {
    final gap = elements[i].box.left - elements[i - 1].box.right;
    if (gap > widest) {
      widest = gap;
      index = i;
    }
  }
  return index;
}

/// 번역 단위 하나(문단 또는 항목). [box]는 줄 상자를 모두 감싼 영역이다.
typedef TextParagraph = ({String text, Rect box, int lineCount});

/// 문단 하나에 묶을 최대 줄 수와 글자 수(번역 지연을 묶어 둔다).
const int maxParagraphLines = 8;
const int maxParagraphLength = 300;

final RegExp _markerPattern = RegExp(
  r'^\s*(?:'
  r'\(\s*[A-Za-z0-9０-９]{1,2}\s*\)|（\s*[A-Za-z0-9０-９]{1,2}\s*）'
  r'|[A-Za-zＡ-Ｚ][.．)）](?=\s|$)'
  r'|[0-9０-９]{1,2}[.．)）](?=\s|$|\D)'
  r'|[①-⑳•・·●○■□▶►◆◇※\-–—*]'
  r')',
);

final RegExp _pricePattern = RegExp(
  r'(?:[¥￥$€£₩]\s*[0-9０-９])|(?:[0-9０-９][0-9０-９,，.]*\s*(?:円|元|원|yen|usd|krw|jpy)?\s*$)',
  caseSensitive: false,
);

final RegExp _cjkPattern = RegExp(r'[぀-ヿ㐀-鿿豈-﫿]');
final RegExp _latinLetterPattern = RegExp(r'[A-Za-z]');

/// [text]가 선택지·목록 항목이나 가격·숫자가 붙은 짧은 줄인지(문단으로 묶지 않는다).
bool isTextItemLine(String text) {
  final trimmed = text.trim();
  if (_markerPattern.hasMatch(trimmed)) {
    return true;
  }
  return trimmed.length <= 24 && _pricePattern.hasMatch(trimmed);
}

bool _isCjk(String text) => _cjkPattern.hasMatch(text);

/// 줄 끝에서 다음 줄로 이어지는지 볼 만큼 긴 줄인지. 짧은 줄(메뉴 이름 등)은 묶지 않는다.
bool _isLongEnough(String text) {
  final length = text.trim().length;
  return _isCjk(text) ? length >= 8 : length >= 16;
}

/// 인식한 줄을 번역 단위로 나눈다. 결과는 위에서 아래 순서다.
///
/// 줄은 같은 열에서 이어지는 앞 줄의 문단에 붙인다(두 열이 한 덩어리로 섞여 와도 열마다 따로 묶는다).
/// 앞 줄과 다음 줄이 모두 아래를 만족해야 이어진다.
/// - 같은 글 덩어리이고, 둘 다 항목 줄이 아니다. 같은 높이 오른쪽 가까이에 [priceBoxes](가격)가 있는 줄은
///   메뉴 항목으로 보고 묶지 않는다(사이에 다른 열 줄이 있거나 멀리 떨어진 가격은 그 줄의 가격으로 보지 않는다).
/// - 앞 줄이 덩어리에서 가장 긴 줄 폭의 70% 이상이고(줄이 차서 넘어간 것), 충분히 길다.
/// - 줄 높이가 비슷하고(1.4배 이내), 세로 간격이 줄 높이 이하이며, 가로로 절반 이상 겹친다(같은 열).
/// - 문단이 [maxParagraphLines]줄·[maxParagraphLength]자를 넘지 않는다.
List<TextParagraph> buildTextParagraphs(
  List<RecognizedTextLine> lines, {
  List<Rect> priceBoxes = const [],
}) {
  final byBlock = <int, List<RecognizedTextLine>>{};
  for (final line in lines) {
    if (line.text.trim().isEmpty) {
      continue;
    }
    byBlock.putIfAbsent(line.block, () => <RecognizedTextLine>[]).add(line);
  }

  final units = <TextParagraph>[];
  void emit(List<RecognizedTextLine> paragraph) => units.add((
    text: joinRecognizedLines([for (final line in paragraph) line.text]),
    box: paragraph
        .map((line) => line.box)
        .reduce((a, b) => a.expandToInclude(b)),
    lineCount: paragraph.length,
  ));

  for (final blockLines in byBlock.values) {
    blockLines.sort((a, b) => a.box.top.compareTo(b.box.top));
    final maxWidth = blockLines.map((line) => line.box.width).reduce(math.max);
    final open = <List<RecognizedTextLine>>[];

    for (final line in blockLines) {
      final item =
          isTextItemLine(line.text) ||
          _hasPriceOnRow(line.box, priceBoxes, lines);
      final target = item
          ? null
          : open.where((paragraph) {
              final last = paragraph.last;
              final length = paragraph.fold<int>(
                0,
                (sum, each) => sum + each.text.trim().length,
              );
              return !_hasPriceOnRow(last.box, priceBoxes, lines) &&
                  _continues(last, line, maxWidth) &&
                  paragraph.length < maxParagraphLines &&
                  length + line.text.trim().length <= maxParagraphLength;
            }).firstOrNull;
      if (target != null) {
        target.add(line);
      } else if (item) {
        emit([line]);
      } else {
        open.add([line]);
      }
    }
    open.forEach(emit);
  }

  units.sort((a, b) {
    final top = a.box.top.compareTo(b.box.top);
    return top != 0 ? top : a.box.left.compareTo(b.box.left);
  });
  return units;
}

final RegExp _letterPattern = RegExp(r'\p{L}', unicode: true);

/// [box] 오른쪽 같은 높이(세로로 절반 이상 겹침)에 그 줄의 가격이 있는지(메뉴 이름 줄).
///
/// 거리는 보지 않는다(폭이 넓은 메뉴판은 이름과 가격이 멀다). 줄과 가격 사이에 글자가 있는 다른 줄
/// ([lines] 중 같은 높이의 다른 열)이 있으면 다른 열의 가격으로 본다.
bool _hasPriceOnRow(
  Rect box,
  List<Rect> priceBoxes,
  List<RecognizedTextLine> lines,
) {
  bool sameRow(Rect a, Rect b) =>
      math.min(a.bottom, b.bottom) - math.max(a.top, b.top) >=
      math.min(a.height, b.height) * 0.5;
  for (final price in priceBoxes) {
    if (price.left < box.center.dx || !sameRow(box, price)) {
      continue;
    }
    final between = lines.any(
      (other) =>
          other.box.center.dx > box.right &&
          other.box.center.dx < price.left &&
          sameRow(box, other.box) &&
          _letterPattern.hasMatch(other.text),
    );
    if (!between) {
      return true;
    }
  }
  return false;
}

bool _continues(RecognizedTextLine a, RecognizedTextLine b, double maxWidth) {
  if (isTextItemLine(a.text) || isTextItemLine(b.text)) {
    return false;
  }
  if (a.box.width < maxWidth * 0.7 || !_isLongEnough(a.text)) {
    return false;
  }
  final lowHeight = math.min(a.box.height, b.box.height);
  final highHeight = math.max(a.box.height, b.box.height);
  if (lowHeight <= 0 || highHeight / lowHeight > 1.4) {
    return false;
  }
  final gap = b.box.top - a.box.bottom;
  if (gap > lowHeight || gap < -lowHeight * 0.5) {
    return false;
  }
  final overlap =
      math.min(a.box.right, b.box.right) - math.max(a.box.left, b.box.left);
  return overlap >= math.min(a.box.width, b.box.width) * 0.5;
}

/// 줄들을 문단 글자로 잇는다. 로마자 사이는 공백으로, 한자·가나 사이는 붙여 잇는다.
/// 영어 줄 끝의 하이픈(`infor-` + `mation`)은 지우고 붙인다.
String joinRecognizedLines(List<String> lines) {
  final buffer = StringBuffer();
  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) {
      continue;
    }
    if (buffer.isEmpty) {
      buffer.write(line);
      continue;
    }
    final current = buffer.toString();
    final last = current[current.length - 1];
    final first = line[0];
    if (last == '-' &&
        current.length >= 2 &&
        _latinLetterPattern.hasMatch(current[current.length - 2]) &&
        _latinLetterPattern.hasMatch(first)) {
      buffer
        ..clear()
        ..write(current.substring(0, current.length - 1))
        ..write(line);
      continue;
    }
    final glue = _isCjk(last) && _isCjk(first) ? '' : ' ';
    buffer
      ..write(glue)
      ..write(line);
  }
  return buffer.toString();
}
