part of 'photo_capture_view.dart';

/// 배율 표시를 보일지 정한다. 평소에는 숨기고, 줌하면 보였다가 마지막 줌 뒤 [hideDelay]가 지나면 숨긴다.
class _ZoomBadgeScope extends StatefulWidget {
  const _ZoomBadgeScope({required this.builder});

  static const Duration hideDelay = Duration(seconds: 2);

  final Widget Function(
    BuildContext context,
    bool badgeVisible,
    VoidCallback showBadge,
  )
  builder;

  @override
  State<_ZoomBadgeScope> createState() => _ZoomBadgeScopeState();
}

class _ZoomBadgeScopeState extends State<_ZoomBadgeScope> {
  Timer? _hideTimer;
  bool _visible = false;

  void _show() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_ZoomBadgeScope.hideDelay, () {
      setState(() => _visible = false);
    });
    // 줌하는 동안 매 프레임 불리므로 바뀔 때만 다시 그린다.
    if (!_visible) {
      setState(() => _visible = true);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _visible, _show);
}

/// 숨긴 배율 표시는 자리만 남기고(위 띠가 움직이지 않게) 누를 수 없고 낭독기도 읽지 않는다.
class _FadingZoomBadge extends StatelessWidget {
  const _FadingZoomBadge({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          // 핀치하자마자 보이게 빠르게 나타나고, 사라질 때는 더 짧게 한다.
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : Duration(milliseconds: visible ? 150 : 100),
          curve: Curves.easeOut,
          child: child,
        ),
      ),
    );
  }
}

/// 미리보기 위 두 손가락 줌. 손가락을 댄 순간의 배율에 벌린 비율을 곱해 알린다.
class _PinchZoom extends StatefulWidget {
  const _PinchZoom({
    required this.enabled,
    required this.level,
    required this.onChanged,
    required this.onPinch,
    required this.child,
  });

  final bool enabled;
  final ValueListenable<double> level;
  final ValueChanged<double>? onChanged;

  /// 두 손가락으로 줌하는 동안과 손가락을 뗄 때 알린다(배율이 범위 끝이라 그대로여도).
  final VoidCallback onPinch;
  final Widget child;

  @override
  State<_PinchZoom> createState() => _PinchZoomState();
}

class _PinchZoomState extends State<_PinchZoom> {
  double? _startLevel;
  bool _pinched = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: (_) => _startLevel = widget.level.value,
      onScaleUpdate: (details) {
        final start = _startLevel;
        // 한 손가락 끌기는 줌이 아니다.
        if (start == null || details.pointerCount < 2) {
          return;
        }
        _pinched = true;
        widget.onPinch();
        widget.onChanged?.call(start * details.scale);
      },
      onScaleEnd: (_) {
        _startLevel = null;
        if (_pinched) {
          _pinched = false;
          widget.onPinch();
        }
      },
      child: widget.child,
    );
  }
}

/// 하단 가운데 배율 표시(누르면 기본 배율로). 양옆 버튼과 같은 반투명 바탕이며,
/// 1×가 아니면 켜진 플래시와 같은 노랑 글자로 바뀌어 "확대됨, 눌러 되돌리기"를 알린다.
class _ZoomBadge extends StatelessWidget {
  const _ZoomBadge({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  static final String _defaultLabel = PhotoCaptureView.zoomLabel(1);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final zoomed = label != _defaultLabel;
    final foreground = zoomed
        ? _SideButton._selectedColor
        : colorScheme.onSurface;
    // 보이는 높이는 36이고 누르는 영역은 위아래로 늘려 48로 둔다.
    return Tooltip(
      message: PhotoCaptureView.zoomResetTooltip,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: const Size(56, PhotoCaptureView._zoomHeight),
          tapTargetSize: MaterialTapTargetSize.padded,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(
              Radius.circular(AppTheme.cornerRadius),
            ),
          ),
          backgroundColor: colorScheme.scrim.withValues(alpha: .45),
          foregroundColor: foreground,
          disabledBackgroundColor: colorScheme.scrim.withValues(alpha: .3),
          disabledForegroundColor: colorScheme.onSurface.withValues(alpha: .38),
          // 바탕이 반투명이라 밝은 사진 위에서도 읽히게 글자에 그림자를 더한다.
          textStyle: theme.textTheme.labelLarge?.copyWith(
            shadows: PhotoCaptureView._textShadow,
          ),
        ),
        // 낭독기는 "×"를 곱하기로 읽을 수 있어 "배"로 읽힌다.
        child: Text(
          label,
          maxLines: 1,
          semanticsLabel: '카메라 배율 ${label.replaceAll('×', '배')}',
        ),
      ),
    );
  }
}
