import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../presentation/assistant/assistant_phrases.dart';
import '../../providers/assistant/assistant_state.dart';

/// 말풍선 하나. 종류에 따라 다시 시도·결과 보기·오프라인 바로가기 버튼을 붙인다.
class AssistantBubbleView extends StatelessWidget {
  const AssistantBubbleView({
    super.key,
    required this.bubble,
    required this.enabled,
    required this.onRetry,
    required this.onOpenResult,
    required this.onOpenTab,
  });

  final AssistantBubble bubble;

  /// 요청 중에는 다시 시도를 막는다.
  final bool enabled;
  final ValueChanged<String> onRetry;
  final ValueChanged<String> onOpenResult;
  final ValueChanged<int> onOpenTab;

  // 오프라인에서도 되는 기능(docs/ai-assistant/03-tool-execution/offline.md).
  static const _offlineTabs = <(String, IconData, int)>[
    ('일정', Icons.event_note, 3),
    ('번역', Icons.translate, 2),
    ('환율', Icons.attach_money, 0),
  ];

  /// 말풍선 모서리. 앱의 카드·입력창 둥글기(0~7) 안에서 조금 더 부드럽게 둔다.
  static const _radius = BorderRadius.all(Radius.circular(7));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isUser = bubble.role == AssistantBubbleRole.user;

    // 상태마다 색과 아이콘을 달리해 연결 문제·지연·오류를 한눈에 구분한다.
    final (Color background, Color foreground, IconData? statusIcon) = isUser
        ? (colors.primaryContainer, colors.onPrimaryContainer, null)
        : switch (bubble.kind) {
            AssistantBubbleKind.normal => (
              colors.surfaceContainerHigh,
              colors.onSurface,
              null,
            ),
            AssistantBubbleKind.offline => (
              colors.warningContainer,
              colors.onWarningContainer,
              Icons.cloud_off_outlined,
            ),
            AssistantBubbleKind.slow => (
              colors.warningContainer,
              colors.onWarningContainer,
              Icons.schedule,
            ),
            AssistantBubbleKind.error => (
              colors.errorContainer,
              colors.onErrorContainer,
              Icons.error_outline,
            ),
          };

    final retryText = bubble.retryText;
    final resultActionId = bubble.resultActionId;
    final message = SelectableText(
      bubble.text,
      style: theme.textTheme.bodyLarge?.copyWith(color: foreground),
    );

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: background, borderRadius: _radius),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (statusIcon == null)
                message
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2, right: 8),
                      // 문장이 같은 내용을 말하므로 낭독기는 아이콘을 건너뛴다.
                      child: Icon(statusIcon, size: 20, color: foreground),
                    ),
                    Expanded(child: message),
                  ],
                ),
              if (bubble.kind == AssistantBubbleKind.offline) ...[
                const SizedBox(height: 12),
                Text(
                  AssistantPhrases.offlineHint,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: foreground,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (label, icon, index) in _offlineTabs)
                      OutlinedButton.icon(
                        onPressed: () => onOpenTab(index),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: foreground,
                          side: BorderSide(color: foreground),
                        ),
                        icon: Icon(icon, size: 18),
                        label: Text(label),
                      ),
                    if (retryText != null)
                      FilledButton.icon(
                        onPressed: enabled ? () => onRetry(retryText) : null,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('다시 시도'),
                      ),
                  ],
                ),
              ] else if (retryText != null) ...[
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: enabled ? () => onRetry(retryText) : null,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('다시 시도'),
                ),
              ],
              if (resultActionId != null) ...[
                const SizedBox(height: 8),
                FilledButton.tonal(
                  onPressed: () => onOpenResult(resultActionId),
                  child: const Text('결과 보기'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
