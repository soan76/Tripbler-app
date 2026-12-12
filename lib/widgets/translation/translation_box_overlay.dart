import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/translation/photo_paragraphs.dart' show unreadableMarker;

part 'translation_box_fit.dart';
part 'translation_box_layout.dart';
part 'translation_box_space.dart';

/// 덮어 그릴 번역 하나. [box]는 [TranslationBoxOverlay]를 그리는 영역의 좌표로 옮긴 원문 영역이고,
/// [lineCount]는 원문 줄 수(글자 크기·줄 간격을 정할 때 쓴다)다.
@immutable
class TranslationBox {
  const TranslationBox(
    this.box,
    this.lineCount,
    this.translated, {
    this.id,
    this.uncertain = false,
    this.fallback = false,
  });

  final Rect box;
  final int lineCount;
  final String translated;

  /// 누를 때 [TranslationBoxOverlay.onBoxTap]에 넘길 값. 없으면 눌러도 알리지 않는다.
  final String? id;

  /// 읽기·번역이 불확실한 번역인지. 화면에 경고 표시는 그리지 않고 낭독기 문구로만 알린다.
  final bool uncertain;

  /// 사진 없이 글자만으로 번역했으면 안내 표시를 붙인다.
  final bool fallback;
}

/// 번역을 원문 자리에 흰 상자로 덮어 그린다. 상자는 원문 영역을 가리고, 번역 글자는 그 상자 크기에 맞춘다.
///
/// 번역문을 사진 위에서 바로 읽을 수 있게 늘 흰 상자로 그린다. 상자끼리 겹치지 않고 [obstacles]를 가리지
/// 않으며, 넘치면 빈 곳으로 넓히고 글자를 읽을 수 있는 크기까지 줄여 되도록 전문을 보인다. 그래도 넘치면
/// 말줄임한다(전문은 상자를 눌러 본다). 원문 줄 자리마저 다른 상자·[obstacles]에 다 덮였으면 그 원문은
/// 이미 보이지 않으므로 그 번역 상자는 그리지 않는다.
///
/// 좌표 변환(사진 → 화면)은 부르는 쪽이 맡는다. [onBoxTap]이 있으면 배치된 상자를 누를 때
/// 그 상자의 [TranslationBox.id]를 알린다. 없으면 터치를 받지 않는다.
class TranslationBoxOverlay extends StatefulWidget {
  const TranslationBoxOverlay({
    super.key,
    required this.boxes,
    this.obstacles = const [],
    this.onBoxTap,
  });

  /// 그릴 번역. 같은 결과면 같은 목록 객체를 넘겨야 다시 배치하지 않는다.
  final List<TranslationBox> boxes;

  /// 상자가 가려선 안 되는 영역(그리는 영역 좌표): 사진의 가격, 번역하지 않은 이웃 원문 등.
  /// 같은 입력이면 같은 목록 객체를 넘겨야 다시 배치하지 않는다.
  final List<Rect> obstacles;

  /// 배치된 상자를 눌렀을 때 그 상자의 id를 받는다.
  final ValueChanged<String>? onBoxTap;

  /// 불확실·대체 번역 표시 문구(낭독기용).
  static const String uncertainLabel = '불확실한 번역';
  static const String fallbackLabel = '글자만으로 번역';

  /// 덮어 그리는 번역 글자의 최소 크기(글자 배율 1 기준). 원문이 이보다 작아도 이 크기로 읽히게 그린다.
  static const double minFontSize = 12;

  // 시스템 글자 크기를 따르되, 덮어 그린 번역이 이웃 줄을 지나치게 가리지 않도록 상한을 둔다.
  static const double _maxTextScale = 1.5;

  @override
  State<TranslationBoxOverlay> createState() => _TranslationBoxOverlayState();
}

/// 배치 입력. 번역 목록은 같은 결과면 같은 객체라 `==`(동일성)로 바뀜을 안다.
typedef _LayoutKey = ({
  List<TranslationBox> boxes,
  List<Rect> obstacles,
  Size size,
  TextStyle style,
  double minFontSize,
  TextDirection textDirection,
});

class _TranslationBoxOverlayState extends State<TranslationBoxOverlay> {
  _LayoutKey? _layoutKey;
  _TranslationBoxLayout? _layout;

  @override
  void dispose() {
    _layout?.dispose();
    super.dispose();
  }

  // 결과·크기·글자 모양이 바뀔 때만 다시 배치한다(다시 그리기만 할 때는 저장한 배치를 쓴다).
  _TranslationBoxLayout _layoutFor(_LayoutKey key) {
    final current = _layout;
    if (current != null && _layoutKey == key) {
      return current;
    }
    current?.dispose();
    final layout = _TranslationBoxLayout.compute(
      lines: key.boxes,
      obstacles: key.obstacles,
      size: key.size,
      baseStyle: key.style,
      minFontSize: key.minFontSize,
      textDirection: key.textDirection,
    );
    _layoutKey = key;
    _layout = layout;
    return layout;
  }

  @override
  Widget build(BuildContext context) {
    final boxes = widget.boxes;
    if (boxes.isEmpty) {
      return const SizedBox.shrink();
    }

    // 글자 모양(글꼴·굵기)은 테마를 따르고, 크기는 원문 상자에 맞춰 정한다.
    final baseStyle =
        Theme.of(context).textTheme.titleMedium ?? const TextStyle();
    final minSize = MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: TranslationBoxOverlay._maxTextScale)
        .scale(TranslationBoxOverlay.minFontSize);
    final textDirection = Directionality.of(context);

    final onBoxTap = widget.onBoxTap;
    return IgnorePointer(
      ignoring: onBoxTap == null,
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            final layout = _layoutFor((
              boxes: boxes,
              obstacles: widget.obstacles,
              size: size,
              style: baseStyle,
              minFontSize: minSize,
              textDirection: textDirection,
            ));
            return Semantics(
              label: '번역\n${boxes.map(_semanticsLine).join('\n')}',
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapUp: onBoxTap == null
                    ? null
                    : (details) {
                        final id = layout.idAt(details.localPosition);
                        if (id != null) {
                          onBoxTap(id);
                        }
                      },
                child: CustomPaint(
                  size: size,
                  painter: _TranslationBoxPainter(layout),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// 배치해 둔 배경 상자와 글자를 그리기만 한다.
class _TranslationBoxPainter extends CustomPainter {
  _TranslationBoxPainter(this.layout);

  final _TranslationBoxLayout layout;

  // 색: 사진 위에 그려 바탕이 늘 사진이라 앱 테마(라이트/다크)와 상관없이 고정한다.
  // 거의 불투명한 밝은 바탕 + 아주 어두운 글자로 원문을 가리고 대비를 지킨다(인쇄물을 닮아 읽기 편하다).
  // 옅은 어두운 테두리는 흰 종이 위에서도 "덮어 그린 번역"의 경계가 보이게 한다.
  static const Color _background = Color(0xF7FFFFFF);
  static const Color textColor = Color(0xFF1B1B1F);

  // `[읽을 수 없음]` 부분과 표시 아이콘 색. 흰 바탕에서 4.5:1 이상 대비를 지킨다.
  static const Color unreadableColor = Color(0xFF6B6B73);
  static const Color fallbackColor = Color(0xFF1F5FAF);
  static const Color _border = Color(0x59000000);
  static const double _borderWidth = 1;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final background = Paint()..color = _background;
    final border = Paint()
      ..color = _border
      ..style = PaintingStyle.stroke
      ..strokeWidth = _borderWidth;

    for (final line in layout.lines) {
      canvas.drawRRect(line.box, background);
      canvas.drawRRect(line.box.deflate(_borderWidth / 2), border);
      // 원문 줄 자리에 맞춘 좁은 상자에서도 글자·표시가 상자 밖(이웃 상자·가격 위)으로 나가지 않게 자른다.
      canvas.save();
      canvas.clipRect(line.box.outerRect);
      line.text.paint(canvas, line.textOffset);
      line.marker?.paint(canvas, line.markerOffset);
      canvas.restore();
    }

    canvas.restore();
  }

  // 배치가 바뀔 때(결과·크기·글자 모양)만 다시 그린다.
  @override
  bool shouldRepaint(_TranslationBoxPainter oldDelegate) =>
      !identical(oldDelegate.layout, layout);
}

String _semanticsLine(TranslationBox box) {
  return [
    box.translated,
    if (box.uncertain) TranslationBoxOverlay.uncertainLabel,
    if (box.fallback) TranslationBoxOverlay.fallbackLabel,
  ].join(', ');
}

/// 테스트용: 번역 글자 배치를 계산한 횟수.
@visibleForTesting
int debugTranslationBoxLayoutCount = 0;

/// 테스트용: 마지막으로 배치한 배경 상자(그리는 영역 좌표). 단위끼리 겹치지 않는지 확인한다.
@visibleForTesting
List<Rect> debugTranslationBoxes = const <Rect>[];

/// 테스트용: 마지막으로 배치한 상자마다의 번역 글자 크기([debugTranslationBoxes]와 같은 순서).
@visibleForTesting
List<double> debugTranslationBoxFontSizes = const <double>[];

/// 테스트용: 마지막으로 배치한 상자마다 번역을 말줄임했는지([debugTranslationBoxes]와 같은 순서).
@visibleForTesting
List<bool> debugTranslationBoxTruncated = const <bool>[];

/// 테스트용: 마지막으로 그린 불확실·대체 표시(표시 영역, 아이콘 글자, 그 표시가 붙은 상자).
@visibleForTesting
List<({Rect rect, String glyphs, Rect box})> debugTranslationBoxMarkers =
    const [];
