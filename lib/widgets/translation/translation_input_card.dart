import 'package:flutter/material.dart';

import '../../providers/translation/text_translation_provider.dart';

/// 번역할 글을 입력하고 결과를 보는 카드. 글과 결과는 카드 안에서 함께 스크롤하고 [actions]는 아래에 고정한다.
class TranslationInputCard extends StatelessWidget {
  const TranslationInputCard({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.state,
    required this.keyboardOpen,
    required this.onChanged,
    required this.onRetry,
    required this.onOpenLanguagePacks,
    required this.actions,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final TextTranslationState state;
  final bool keyboardOpen;
  final ValueChanged<String> onChanged;
  final VoidCallback onRetry;
  final VoidCallback onOpenLanguagePacks;
  final Widget actions;

  /// 글을 쓴 뒤에도 낭독기가 어떤 칸인지 알리는 이름.
  static const String inputLabel = '번역할 내용';
  static const String hint = '번역할 내용을 입력하세요';
  static const String translatingLabel = '번역하는 중';
  static const String failedLabel = '번역하지 못했어요';
  static String usedModelLabel(String name) => '번역 모델: $name';
  static const String previousLabel = '이전 번역';
  static const String retryLabel = '다시 시도';
  static const String languagePackLabel = '언어팩 다운로드';

  /// 키보드가 열렸을 때 카드가 이보다 낮으면 글 볼 자리를 위해 [actions]를 숨긴다.
  static const double _minHeightWithActions = 180;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // 앱 기준(0~7)의 예외: 사용자 요청(2026-12-10).
    final borderRadius = BorderRadius.circular(14);
    return Material(
      color: colorScheme.surfaceContainerHigh,
      borderRadius: borderRadius,
      clipBehavior: Clip.antiAlias,
      // 입력 중이면 카드 테두리로 알린다. 내용 위에 그려 안쪽 여백은 바뀌지 않는다.
      child: ListenableBuilder(
        listenable: focusNode,
        builder: (context, child) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            border: focusNode.hasFocus
                ? Border.all(color: colorScheme.primary, width: 2)
                : null,
          ),
          child: child,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showActions =
                !keyboardOpen || constraints.maxHeight >= _minHeightWithActions;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _buildScroll(context)),
                if (showActions)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: actions,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildScroll(BuildContext context) {
    final theme = Theme.of(context);
    final hasResult = state.status != TextTranslationStatus.idle;
    return LayoutBuilder(
      builder: (context, viewport) => SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 글이 짧아도 빈 자리를 누르면 입력할 수 있다.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: focusNode.requestFocus,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: viewport.maxHeight * (hasResult ? .5 : 1),
                ),
                child: Align(
                  alignment: Alignment.topLeft,
                  heightFactor: 1,
                  child: MergeSemantics(
                    child: Semantics(
                      label: inputLabel,
                      child: TextField(
                        controller: controller,
                        focusNode: focusNode,
                        onChanged: onChanged,
                        maxLines: null,
                        keyboardType: TextInputType.multiline,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontSize: 18,
                          height: 1.5,
                        ),
                        decoration: const InputDecoration(
                          hintText: hint,
                          // 글을 쓰면 두 줄 안내 글의 높이를 비워, 결과가 아래로 밀리지 않게 한다.
                          maintainHintSize: false,
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.all(16),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (hasResult) ...[
              const Divider(height: 1, indent: 16, endIndent: 16),
              Padding(
                padding: const EdgeInsets.all(16),
                child: _buildResult(theme),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildResult(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final style = theme.textTheme.bodyLarge?.copyWith(
      fontSize: 18,
      height: 1.5,
      color: colorScheme.primary,
    );
    final result = SelectableText(state.result, style: style);
    switch (state.status) {
      case TextTranslationStatus.idle:
        return const SizedBox.shrink();
      case TextTranslationStatus.translating:
        return Semantics(
          liveRegion: true,
          child: Text(
            translatingLabel,
            style: style?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        );
      case TextTranslationStatus.completed:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(liveRegion: true, child: result),
            if (state.usedModel case final model?) ...[
              const SizedBox(height: 8),
              Text(
                usedModelLabel(model.name),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        );
      case TextTranslationStatus.failed:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                '$failedLabel\n${state.errorMessage ?? ''}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.error,
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(onPressed: onRetry, child: const Text(retryLabel)),
                if (state.needsLanguagePack)
                  TextButton(
                    onPressed: onOpenLanguagePacks,
                    child: const Text(languagePackLabel),
                  ),
              ],
            ),
            if (state.result.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                previousLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              SelectableText(
                state.result,
                style: style?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ],
          ],
        );
    }
  }
}
