part of 'translation_box_overlay.dart';

// 번역 상자가 쓸 수 있는 빈 영역 계산(순수 계산). 상자끼리, 그리고 이웃 원문·가려선 안 되는 영역과 겹치지 않게
// 원문 영역을 잘라 내고, 넘칠 때 넓힐 수 있는 빈 영역을 찾는다.
abstract final class _BoxSpace {
  // 영역 가장자리 여백, 이웃과의 간격.
  static const double _edge = 4;
  static const double _gap = 2;

  /// 번역 상자의 바탕 영역: [rect](원문 영역)에서 [neighbors](이웃 원문)와 겹치는 부분은 반씩 나눠 잘라 내고,
  /// [blocked](가려선 안 되는 영역·이미 배치한 상자)와 겹치는 부분은 모두 잘라 낸다. 남는 곳이 없으면 null.
  static Rect? base(
    Rect rect, {
    required List<Rect> neighbors,
    required List<Rect> blocked,
    required Rect canvas,
  }) {
    var base = rect.inflate(1).intersect(canvas);
    for (final neighbor in neighbors) {
      base = _trim(base, neighbor, share: true);
    }
    for (final other in blocked) {
      base = _trim(base, other.inflate(_gap / 2), share: false);
    }
    return base.width > 1 && base.height > 1 ? base : null;
  }

  /// [rect]에서 [base]와 겹치는 부분을 잘라 낸 나머지(넓힐 곳을 찾을 때 이웃 원문으로 쓴다).
  static Rect cut(Rect rect, Rect base) => _trim(rect, base, share: false);

  // 넘칠 때 오른쪽으로 넓힐 수 있는 폭의 상한(바탕 영역 폭 배율). 오른쪽에 이웃 원문이 없어도 사진을 지나치게
  // 덮지 않게 한다.
  static const double _maxWidenScale = 2.5;

  /// [base]에서 오른쪽과 아래로 넓힐 수 있는 빈 영역. [blockers]와 [canvas] 가장자리 앞에서 멈추고, 폭은
  /// [base] 폭의 [_maxWidenScale]배를 넘지 않는다.
  static Rect free(
    Rect base, {
    required List<Rect> blockers,
    required Rect canvas,
  }) {
    // 오른쪽: 같은 높이에 있는 오른쪽 영역 앞까지.
    var rightLimit = canvas.right - _edge;
    for (final other in blockers) {
      final sameRow = other.top < base.bottom && other.bottom > base.top;
      if (sameRow && other.left >= base.right - 0.5) {
        rightLimit = math.min(rightLimit, other.left - _gap);
      }
    }
    final width = math.max(
      base.width,
      math.min(rightLimit - base.left, base.width * _maxWidenScale),
    );

    // 아래: 넓힌 폭과 겹치는 아래 영역 바로 위까지.
    final right = base.left + width;
    var bottomLimit = canvas.bottom - _edge;
    for (final other in blockers) {
      final sameColumn = other.left < right && other.right > base.left;
      if (sameColumn && other.top >= base.bottom - 0.5) {
        bottomLimit = math.min(bottomLimit, other.top - _gap);
      }
    }
    final height = math.max(base.height, bottomLimit - base.top);
    return Rect.fromLTWH(base.left, base.top, width, height);
  }

  // [rect]에서 [other]와 겹치는 부분을 잘라 낸다. 왼쪽·오른쪽·위·아래 중 남는 넓이가 가장 큰 쪽을 남긴다
  // (줄 끝의 가격이면 왼쪽, 위아래로 겹친 줄이면 위나 아래가 남는다). [share]면 겹친 영역의 가운데까지만
  // 자른다(이웃 원문과 반씩 나눈다).
  static Rect _trim(Rect rect, Rect other, {required bool share}) {
    if (!rect.overlaps(other)) {
      return rect;
    }
    final overlap = rect.intersect(other);
    final cutX = share ? overlap.center.dx : null;
    final cutY = share ? overlap.center.dy : null;
    final candidates = [
      Rect.fromLTRB(rect.left, rect.top, cutX ?? overlap.left, rect.bottom),
      Rect.fromLTRB(cutX ?? overlap.right, rect.top, rect.right, rect.bottom),
      Rect.fromLTRB(rect.left, rect.top, rect.right, cutY ?? overlap.top),
      Rect.fromLTRB(rect.left, cutY ?? overlap.bottom, rect.right, rect.bottom),
    ];
    double area(Rect r) => r.width > 0 && r.height > 0 ? r.width * r.height : 0;
    final best = candidates.reduce((a, b) => area(b) > area(a) ? b : a);
    return area(best) > 0 ? best : Rect.fromLTWH(rect.left, rect.top, 0, 0);
  }
}
