part of 'translation_box_overlay.dart';

// 번역 상자 배치(글자 크기·넓히기·말줄임)와 그리기. 빈 영역 계산은 translation_box_space.dart,
// 위젯·터치는 translation_box_overlay.dart가 맡는다.

/// 글자 배치 함수: 번역 하나를 [fontSize]로 [maxWidth] 안에 줄바꿈한다. [maxLines]면 넘는 줄을 말줄임한다.
typedef _Layout =
    TextPainter Function(
      TranslationBox line,
      double fontSize, {
      required double maxWidth,
      int? maxLines,
    });

/// 배치를 마친 단위 하나: 배경 상자와 글자.
typedef _PlacedLine = ({
  RRect box,
  Offset textOffset,
  TextPainter text,
  String? id,
  TextPainter? marker,
  Offset markerOffset,
});

// 단위(문단·항목)마다 원문 영역을 가리고 번역을 그 안에 맞춰 배치한다. 번역문을 사진 위에서 바로 읽을 수 있는
// 것을 먼저 지킨다. 상자끼리 겹치지 않고 가려선 안 되는 영역([TranslationBoxOverlay.obstacles], 예: 사진의
// 가격)을 덮지 않는다. 자리가 모자라면 이웃 원문은 덮을 수 있다.
//
// 배치 규칙(앞 단위부터 차례로):
// 1. 바탕 영역: 원문 영역에서 이웃 원문과 겹치는 부분(반씩 나눈다), 가려선 안 되는 영역, 이미 배치한 상자를
//    잘라 낸다(translation_box_space.dart).
// 2. 원문 줄 높이의 80%에서 시작해, 바탕 영역 폭으로 줄바꿈했을 때 높이에 들어가는 가장 큰 글자 크기를 찾는다.
//    최소 크기 아래로는 줄이지 않는다.
// 3. 최소 크기에서도 넘치면 빈 곳으로만 넓힌다. 폭은 오른쪽 빈 곳까지(바탕 영역 폭의 2.5배 이하), 높이는
//    아래로 넓힌다.
// 4. 그래도 넘치면 읽을 수 있는 크기(최소 크기의 75%)까지 줄여 전문을 넣는다. 그래도 넘치면 들어가는 줄까지만
//    그리고 끝을 말줄임(…)으로 표시한다(translation_box_fit.dart).
// 5. 그 크기로 한 줄도 들어가지 않으면 이웃 원문과 나눠 쓰던 몫을 포기하고 원문 줄 자리(이미 그린 상자·가려선
//    안 되는 영역을 잘라 낸 영역) 안에만 그린다. 상자는 그 자리를 넘지 않고, 글자는 그 높이에 맞춰 최소 크기의
//    50%까지 줄인 뒤 말줄임한다. 그 자리가 남지 않으면 원문이 이미 가려져 보이지 않으므로 그 단위는 그리지
//    않는다. 전문은 상자를 눌러 상세 화면에서 본다.
class _TranslationBoxLayout {
  _TranslationBoxLayout._(this.lines);

  final List<_PlacedLine> lines;

  /// [position]을 덮는 상자의 id. 나중에 그린(위에 있는) 상자를 먼저 본다.
  ///
  /// 작은 상자도 손가락으로 누를 수 있게, 덮는 상자가 없으면 [_tapSlop] 안의 가장 가까운 상자를 고른다.
  String? idAt(Offset position) {
    for (final line in lines.reversed) {
      if (line.id != null && line.box.outerRect.contains(position)) {
        return line.id;
      }
    }
    String? nearest;
    var nearestDistance = double.infinity;
    for (final line in lines.reversed) {
      final rect = line.box.outerRect;
      if (line.id == null || !rect.inflate(_tapSlop).contains(position)) {
        continue;
      }
      final dx = math.max(
        0.0,
        math.max(rect.left - position.dx, position.dx - rect.right),
      );
      final dy = math.max(
        0.0,
        math.max(rect.top - position.dy, position.dy - rect.bottom),
      );
      final distance = dx * dx + dy * dy;
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = line.id;
      }
    }
    return nearest;
  }

  // 상자 밖이어도 이 거리(그리는 영역 좌표) 안이면 그 상자를 누른 것으로 본다.
  static const double _tapSlop = 8;

  // 배경 안쪽 여백.
  static const double _padding = 2;

  // 줄 간격(글자 크기 배율): 한 줄 항목, 여러 줄 문단.
  static const double _itemLineSpacing = 1.15;
  static const double _paragraphLineSpacing = 1.25;

  // 자리가 모자라 원문 줄 크기에 맞춰 그릴 때의 줄 간격. 1로 좁히면 글리프 위아래가 상자 밖으로 나가므로
  // 한 줄 항목과 같게 둔다(글자 크기는 줄 높이 ÷ 이 값).
  static const double _tightLineSpacing = _itemLineSpacing;

  factory _TranslationBoxLayout.compute({
    required List<TranslationBox> lines,
    required List<Rect> obstacles,
    required Size size,
    required TextStyle baseStyle,
    required double minFontSize,
    required TextDirection textDirection,
  }) {
    debugTranslationBoxLayoutCount++;

    // 지금 배치하는 단위의 줄 간격. 한 줄 항목은 원문 줄 상자에 맞춰 좁게, 여러 줄 문단은 줄끼리 붙어 보이지
    // 않게 조금 넓힌다(원문 줄 높이의 80% 글자 × 1.25 = 원문 줄 간격).
    var lineSpacing = _itemLineSpacing;

    // 표시 아이콘은 글자와 따로 그리고 그 폭만큼 글자 폭을 줄여 둔다. 말줄임해도 아이콘이 남는다.
    TextPainter layout(
      TranslationBox line,
      double fontSize, {
      required double maxWidth,
      int? maxLines,
    }) {
      final marker = _markerFor(line, fontSize, baseStyle, textDirection);
      final markerWidth = marker == null ? 0.0 : marker.width;
      marker?.dispose();
      maxWidth -= markerWidth;
      return TextPainter(
        text: _spanFor(
          line,
          baseStyle.copyWith(
            color: _TranslationBoxPainter.textColor,
            fontSize: fontSize,
            height: lineSpacing,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
        textDirection: textDirection,
        maxLines: maxLines,
        ellipsis: maxLines == null ? null : '…',
        textWidthBasis: TextWidthBasis.longestLine,
      )..layout(maxWidth: math.max(0, maxWidth));
    }

    final canvas = Offset.zero & size;
    final originals = [for (final line in lines) line.box];
    final placed = <_PlacedLine>[];
    final occupied = <Rect>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final rect = originals[i].intersect(canvas);
      if (rect.width <= 1 || rect.height <= 1) {
        continue;
      }
      lineSpacing = line.lineCount > 1
          ? _paragraphLineSpacing
          : _itemLineSpacing;

      final base = _BoxSpace.base(
        rect,
        neighbors: [
          for (var j = 0; j < originals.length; j++)
            if (j != i) originals[j],
        ],
        blocked: [...obstacles, ...occupied],
        canvas: canvas,
      );
      var area = base;
      var tight = false;
      var text = base == null
          ? null
          : _TextFit.fit(
                  line,
                  base,
                  layout: layout,
                  minFontSize: minFontSize,
                ) ??
                _TextFit.overflowing(
                  line,
                  _BoxSpace.free(
                    base,
                    blockers: [
                      for (var j = 0; j < originals.length; j++)
                        if (j != i) _BoxSpace.cut(originals[j], base),
                      ...obstacles,
                      ...occupied,
                    ],
                    canvas: canvas,
                  ),
                  minFontSize: minFontSize,
                  lineSpacing: lineSpacing,
                  layout: layout,
                );

      if (text == null) {
        // 빈 곳이 모자란다: 이웃 원문과 나눠 쓰던 몫을 포기하고 원문 줄 자리(이미 그린 상자·가격 등을 잘라
        // 낸 영역) 안에만 그린다. 그 자리가 남지 않으면 원문이 이미 다른 상자나 가려선 안 되는 영역 아래에
        // 있어 보이지 않으므로, 겹쳐 그리지 않고 이 단위는 건너뛴다.
        final tightArea = _BoxSpace.base(
          rect,
          neighbors: const [],
          blocked: [...obstacles, ...occupied],
          canvas: canvas,
        )?.deflate(1);
        if (tightArea == null ||
            tightArea.width <= 0 ||
            tightArea.height <= 0) {
          continue;
        }
        tight = true;
        lineSpacing = _tightLineSpacing;
        area = tightArea;
        text =
            _TextFit.fit(
              line,
              area,
              layout: layout,
              minFontSize: minFontSize,
            ) ??
            _TextFit.forced(
              line,
              area,
              minFontSize: minFontSize,
              lineSpacing: lineSpacing,
              layout: layout,
            );
      }

      final marker = _markerFor(
        line,
        (text.text! as TextSpan).style!.fontSize!,
        baseStyle,
        textDirection,
      );
      final box = _boxFor(
        area!,
        text,
        marker?.width ?? 0,
        canvas,
        tight: tight,
      );
      occupied.add(box);
      final radius = Radius.circular(
        math.min(AppTheme.cornerRadius, box.shortestSide / 2),
      );
      // 한 줄 항목은 세로 가운데, 여러 줄 문단은 위에서부터 그린다. 원문 줄 자리에 맞춘 상자([tight])는 위아래
      // 여백이 없어 늘 가운데에 둔다.
      final centered =
          tight || line.lineCount <= 1 && text.computeLineMetrics().length <= 1;
      final textOffset = Offset(
        box.left + _padding,
        centered
            ? box.top + (box.height - text.height) / 2
            : box.top + _padding,
      );
      // 아이콘은 첫 줄 오른쪽 끝(상자 안쪽 여백 앞)에 둔다.
      final firstLine = text.computeLineMetrics().firstOrNull;
      final firstLineHeight = firstLine?.height ?? text.height;
      placed.add((
        box: RRect.fromRectAndRadius(box, radius),
        textOffset: textOffset,
        text: text,
        id: line.id,
        marker: marker,
        markerOffset: marker == null
            ? Offset.zero
            : Offset(
                box.right - _padding - marker.width,
                textOffset.dy + (firstLineHeight - marker.height) / 2,
              ),
      ));
    }
    assert(() {
      debugTranslationBoxes = [for (final line in placed) line.box.outerRect];
      debugTranslationBoxFontSizes = [
        for (final line in placed)
          (line.text.text! as TextSpan).style!.fontSize!,
      ];
      debugTranslationBoxTruncated = [
        for (final line in placed) line.text.didExceedMaxLines,
      ];
      debugTranslationBoxMarkers = [
        for (final line in placed)
          if (line.marker case final marker?)
            (
              rect: line.markerOffset & marker.size,
              glyphs: marker.plainText,
              box: line.box.outerRect,
            ),
      ];
      return true;
    }());
    return _TranslationBoxLayout._(placed);
  }

  // 번역 글자. `[읽을 수 없음]`은 다른 색으로 그린다.
  static TextSpan _spanFor(TranslationBox line, TextStyle style) {
    final parts = line.translated.split(unreadableMarker);
    final markerStyle = style.copyWith(
      color: _TranslationBoxPainter.unreadableColor,
    );
    return TextSpan(
      style: style,
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0) TextSpan(text: unreadableMarker, style: markerStyle),
          if (parts[i].isNotEmpty) TextSpan(text: parts[i]),
        ],
      ],
    );
  }

  // 대체 번역(ⓘ) 표시. 불확실한 번역에는 경고 표시를 그리지 않는다(낭독기 문구와 상세 시트로만 알린다).
  // 표시가 없으면 null.
  static TextPainter? _markerFor(
    TranslationBox line,
    double fontSize,
    TextStyle baseStyle,
    TextDirection textDirection,
  ) {
    if (!line.fallback) {
      return null;
    }
    TextSpan glyph(IconData icon, Color color) => TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: baseStyle.copyWith(
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: fontSize,
        height: 1,
        color: color,
      ),
    );
    return TextPainter(
      text: TextSpan(
        style: baseStyle.copyWith(fontSize: fontSize, height: 1),
        children: [
          const TextSpan(text: ' '),
          glyph(fallbackIcon, _TranslationBoxPainter.fallbackColor),
        ],
      ),
      textDirection: textDirection,
      maxLines: 1,
    )..layout();
  }

  static const IconData fallbackIcon = Icons.info_outline;

  // 바탕 영역을 덮으면서 번역 글자가 들어가는 배경 영역. 넓힐 때는 오른쪽·아래로만 넓혀 빈 영역 안에 둔다.
  // 자리가 모자라 원문 줄 자리에 맞춘 상자([tight])는 그 자리([base]) 그대로다. 글자 크기와 관계없이 넓히거나
  // 높이지 않아 이미 그린 상자·가려선 안 되는 영역과 겹치지 않는다(넘치는 글자는 상자로 clip한다).
  static Rect _boxFor(
    Rect base,
    TextPainter painter,
    double markerWidth,
    Rect canvas, {
    bool tight = false,
  }) {
    if (tight) {
      return base.intersect(canvas);
    }
    final width = math.max(
      base.width,
      painter.width + markerWidth + _padding * 2,
    );
    final height = math.max(base.height, painter.height + _padding * 2);
    return Rect.fromLTWH(
      base.left,
      base.top.clamp(canvas.top, math.max(canvas.top, canvas.bottom - height)),
      math.min(width, canvas.right - base.left),
      math.min(height, canvas.bottom - canvas.top),
    );
  }

  void dispose() {
    for (final line in lines) {
      line.text.dispose();
      line.marker?.dispose();
    }
  }
}
