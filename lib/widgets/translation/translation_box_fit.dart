part of 'translation_box_overlay.dart';

// 번역 글자 크기 맞추기(배치할 영역이 정해진 뒤). 번역문을 되도록 끝까지 보이게, 읽을 수 있는 크기까지 줄인 뒤에만
// 말줄임한다. 영역 계산은 translation_box_space.dart, 배치 순서는 translation_box_layout.dart가 맡는다.
abstract final class _TextFit {
  // 글자 크기 이진 탐색 정밀도(논리 픽셀).
  static const double _fontSizePrecision = 0.5;

  // 빈 영역에 읽을 수 있는 크기 글자가 이만큼(글자 수) 들어가지 않으면 원문 줄 크기에 맞춰 그린다.
  static const double _minReadableChars = 2;

  // 자리가 모자랄 때 줄일 수 있는 가장 작은 글자 크기(최소 크기 배율).
  static const double _minReadableScale = 0.75;

  // 원문 줄 자리에 맞춰 그릴 때([forced]) 줄일 수 있는 가장 작은 글자 크기(최소 크기 배율). 상자가 원문 줄
  // 자리를 넘지 않게 하려고 [_minReadableScale]보다 더 줄인다.
  static const double _tightMinScale = 0.5;

  static const double _padding = _TranslationBoxLayout._padding;

  /// 바탕 영역 안에 들어가는 가장 큰 글자 크기(원문 줄 높이의 80% ~ 최소 크기). 최소 크기도 넘치면 null.
  static TextPainter? fit(
    TranslationBox line,
    Rect base, {
    required _Layout layout,
    required double minFontSize,
  }) {
    final largest = math.max(
      line.box.height / math.max(1, line.lineCount) * 0.8,
      minFontSize,
    );
    return _largestFitting(
      line,
      width: base.width - _padding * 2,
      height: base.height - _padding * 2,
      low: minFontSize,
      high: largest,
      layout: layout,
    );
  }

  /// 최소 크기에서도 바탕 영역에 들어가지 않는 번역: 넓힌 빈 영역([region]) 안에서 그린다.
  ///
  /// 전문이 들어가는 가장 큰 크기(읽을 수 있는 크기 ~ 최소 크기)를 찾고, 읽을 수 있는 크기로도 넘치면 그 크기로
  /// 들어가는 줄까지만 그리고 말줄임한다. 읽을 수 있는 크기로 글자 두 자·한 줄도 들어가지 않으면 null.
  static TextPainter? overflowing(
    TranslationBox translated,
    Rect region, {
    required double minFontSize,
    required double lineSpacing,
    required _Layout layout,
  }) {
    final width = region.width - _padding * 2;
    final height = region.height - _padding * 2;
    final readable = minFontSize * _minReadableScale;
    if (height < readable * lineSpacing - 0.5 ||
        width < readable * _minReadableChars) {
      return null;
    }
    final whole = _largestFitting(
      translated,
      width: width,
      height: height + 0.5,
      low: readable,
      high: math.max(readable, math.min(minFontSize, height / lineSpacing)),
      layout: layout,
    );
    if (whole != null) {
      return whole;
    }
    final maxLines = math.max(1, (height / (readable * lineSpacing)).floor());
    return layout(translated, readable, maxWidth: width, maxLines: maxLines);
  }

  /// 자리가 모자라도 번역을 그린다: 위아래 여백 없이 [area] 높이에 맞춘 글자 크기(최소 크기의
  /// [_tightMinScale] ~ 최소 크기)로 [area] 안에 들어가는 줄까지(적어도 한 줄) 그리고 넘치면 말줄임한다.
  /// [area] 밖으로 넓히지 않는다. 그 크기로 한 줄도 들어가지 않거나 폭이 모자라 넘치는 글자는 상자 경계에서
  /// 잘린다(그리는 쪽이 상자로 clip한다).
  static TextPainter forced(
    TranslationBox translated,
    Rect area, {
    required double minFontSize,
    required double lineSpacing,
    required _Layout layout,
  }) {
    final height = area.height;
    final fontSize = (height / lineSpacing).clamp(
      minFontSize * _tightMinScale,
      minFontSize,
    );
    final maxLines = math.max(1, (height / (fontSize * lineSpacing)).floor());
    return layout(
      translated,
      fontSize,
      maxWidth: area.width - _padding * 2,
      maxLines: maxLines,
    );
  }

  // [width]로 줄바꿈했을 때 [height] 안에 전문이 들어가는 [low]~[high] 사이 가장 큰 글자 크기. [low]도 넘치면 null.
  static TextPainter? _largestFitting(
    TranslationBox line, {
    required double width,
    required double height,
    required double low,
    required double high,
    required _Layout layout,
  }) {
    TextPainter? fitsAt(double fontSize) {
      final painter = layout(line, fontSize, maxWidth: width);
      if (painter.height <= height) {
        return painter;
      }
      painter.dispose();
      return null;
    }

    final largest = fitsAt(high);
    if (largest != null || high <= low) {
      return largest;
    }
    var best = fitsAt(low);
    if (best == null) {
      return null;
    }
    // 가장 작은 크기는 들어가고 가장 큰 크기는 넘친다: 들어가는 가장 큰 크기를 이진 탐색한다.
    while (high - low > _fontSizePrecision) {
      final middle = (low + high) / 2;
      final painter = fitsAt(middle);
      if (painter == null) {
        high = middle;
      } else {
        best!.dispose();
        best = painter;
        low = middle;
      }
    }
    return best;
  }
}
