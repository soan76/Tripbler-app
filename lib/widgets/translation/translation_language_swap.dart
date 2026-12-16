import 'package:flutter/material.dart';

import '../charts/chart_swap_motion.dart';
import '../charts/swap_pair_layout.dart';
import 'photo/photo_language_pill.dart' show PhotoLanguagePill;

/// 원문 언어 ⇄ 번역 언어 줄. 교환하면 두 언어가 자리를 바꾸고 아이콘이 반 바퀴 돈다(통화 교환과 같은 움직임).
class TranslationLanguageSwap extends StatefulWidget {
  const TranslationLanguageSwap({
    super.key,
    required this.sourceLabel,
    required this.targetLabel,
    required this.onPickSource,
    required this.onPickTarget,
    required this.onSwap,
    this.oneWay = false,
  });

  final String sourceLabel;
  final String targetLabel;
  final VoidCallback onPickSource;
  final VoidCallback onPickTarget;

  /// null이면(원문이 자동 감지) 바꿀 수 없다.
  final VoidCallback? onSwap;

  /// true면 양방향 화살표 대신 오른쪽 화살표를 보인다. 늘 오른쪽을 가리키도록 교환해도 돌리지 않는다.
  final bool oneWay;

  static const double height = 48;

  @override
  State<TranslationLanguageSwap> createState() =>
      _TranslationLanguageSwapState();
}

class _TranslationLanguageSwapState extends State<TranslationLanguageSwap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: chartSwapDuration,
  );
  late final Animation<double> _turns = _motion.drive(
    Tween(begin: 0, end: 0.5),
  );
  bool _swapped = false;

  void _swap() {
    setState(() => _swapped = !_swapped);
    final target = _swapped ? 1.0 : 0.0;
    if (reduceMotionOf(context)) {
      _motion.value = target;
    } else {
      _motion.animateTo(target, curve: chartSwapCurve);
    }
    widget.onSwap!();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideWidth =
            (constraints.maxWidth - TranslationLanguageSwap.height) / 2;
        // 교환하면 같은 위젯이 반대 자리로 옮겨 가도록 처음 자리를 키로 둔다.
        Widget side(bool source) => SizedBox(
          key: ValueKey(source != _swapped ? 'language-a' : 'language-b'),
          width: sideWidth,
          height: TranslationLanguageSwap.height,
          child: _LanguageButton(
            semanticsLabel: source
                ? PhotoLanguagePill.sourceLabel
                : PhotoLanguagePill.targetLabel,
            label: source ? widget.sourceLabel : widget.targetLabel,
            onTap: source ? widget.onPickSource : widget.onPickTarget,
          ),
        );
        return SwapPairLayout(
          progress: _motion,
          swapped: _swapped,
          children: [
            side(true),
            SizedBox.square(
              key: const ValueKey('language-swap'),
              dimension: TranslationLanguageSwap.height,
              child: IconButton(
                tooltip: PhotoLanguagePill.swapTooltip,
                color: colorScheme.primary,
                onPressed: widget.onSwap == null ? null : _swap,
                icon: widget.oneWay
                    ? const Icon(Icons.arrow_forward)
                    : RotationTransition(
                        turns: _turns,
                        child: const Icon(Icons.swap_horiz),
                      ),
              ),
            ),
            side(false),
          ],
        );
      },
    );
  }
}

class _LanguageButton extends StatelessWidget {
  const _LanguageButton({
    required this.semanticsLabel,
    required this.label,
    required this.onTap,
  });

  final String semanticsLabel;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$semanticsLabel: $label',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: onTap,
          // 좁거나 글자가 커도 언어 이름을 자르지 않고 줄여 맞춘다.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: Theme.of(context).textTheme.titleMedium),
                const Icon(Icons.arrow_drop_down, size: 22),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
