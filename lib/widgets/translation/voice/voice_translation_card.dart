import 'package:flutter/material.dart';

import '../../../providers/translation/voice_translation_state.dart';
import '../translation_input_card.dart';
import '../translation_language_picker.dart';

/// 발화 하나의 카드: 위에 원문, 가로 구분선 아래에 번역문.
///
/// 상대에게 화면을 보여 주는 일이 많아 번역문을 가장 크게 둔다. 두 칸 위에 언어 이름을 달아
/// 원문과 번역을 글자 크기와 언어 이름으로 함께 구분한다.
class VoiceTranslationCard extends StatelessWidget {
  const VoiceTranslationCard({
    super.key,
    required this.card,
    required this.onRetry,
    required this.onOpenLanguagePacks,
    required this.onTogglePlay,
    this.playing = false,
  });

  final VoiceCard card;
  final VoidCallback onRetry;
  final VoidCallback onOpenLanguagePacks;

  /// 번역문을 읽거나 멈춘다. null이면 누를 수 없다(마이크를 쓰는 중).
  final VoidCallback? onTogglePlay;

  /// 이 카드의 번역문을 읽는 중인지.
  final bool playing;

  static const String listeningLabel = '듣는 중';
  static const String waitingLabel = '말이 끝나면 번역해요';
  static const String onDeviceLabel = '기기 번역';
  static String playLabel(String language) => '$language 발음 듣기';
  static String stopLabel(String language) => '$language 발음 멈추기';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final text = theme.textTheme;
    final listening = card.status == VoiceCardStatus.listening;
    final completed = card.status == VoiceCardStatus.completed;
    final languageStyle = text.labelMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    return Material(
      // 상대가 말해 번역을 받는 카드는 파란색으로 구분한다.
      color: card.incoming
          ? colorScheme.primaryContainer
          : colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, completed ? 0 : 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text.rich(
                  TextSpan(
                    text: translationLanguageLabel(card.sourceCode),
                    children: [
                      if (listening)
                        TextSpan(
                          text: ' · $listeningLabel',
                          style: TextStyle(color: colorScheme.primary),
                        ),
                    ],
                  ),
                  style: languageStyle,
                ),
                const SizedBox(height: 4),
                Semantics(
                  liveRegion: listening,
                  child: Text(card.original, style: text.bodyLarge),
                ),
                Divider(
                  height: 24,
                  color: card.incoming
                      ? colorScheme.onPrimaryContainer.withValues(alpha: 0.3)
                      : null,
                ),
                Text(
                  translationLanguageLabel(card.targetCode),
                  style: languageStyle,
                ),
                const SizedBox(height: 4),
                _buildTranslation(context),
              ],
            ),
          ),
          if (completed) _buildFooter(context),
        ],
      ),
    );
  }

  /// 번역이 끝난 카드의 맨 아래 줄: 왼쪽에 번역 모델, 오른쪽 끝에 발음 듣기 아이콘 버튼.
  Widget _buildFooter(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final language = translationLanguageLabel(card.targetCode);
    return Padding(
      // 터치 영역은 48로 두고, 아이콘(24)의 끝을 카드 안쪽 여백 16에 맞춘다.
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: card.onDevice || card.usedModel != null
                ? Text(
                    card.onDevice
                        ? onDeviceLabel
                        : TranslationInputCard.usedModelLabel(
                            card.usedModel!.name,
                          ),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          IconButton(
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            color: colorScheme.primary,
            onPressed: onTogglePlay,
            tooltip: playing ? stopLabel(language) : playLabel(language),
            icon: Icon(playing ? Icons.stop : Icons.volume_up, size: 24),
          ),
        ],
      ),
    );
  }

  Widget _buildTranslation(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final text = theme.textTheme;
    final muted = text.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    switch (card.status) {
      case VoiceCardStatus.listening:
        return Text(waitingLabel, style: muted);
      case VoiceCardStatus.translating:
        return Row(
          children: [
            const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(TranslationInputCard.translatingLabel, style: muted),
            ),
          ],
        );
      case VoiceCardStatus.completed:
        // 상대가 읽을 글이라 가장 크고 진하게 둔다. 강조색 대신 onSurface로 야외 대비를 지킨다.
        return Semantics(
          liveRegion: true,
          child: Text(
            card.translated ?? '',
            style: text.titleLarge?.copyWith(color: colorScheme.onSurface),
          ),
        );
      case VoiceCardStatus.failed:
        final message = card.errorMessage;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                message == null || message.isEmpty
                    ? TranslationInputCard.failedLabel
                    : '${TranslationInputCard.failedLabel}\n$message',
                style: text.bodyMedium?.copyWith(color: colorScheme.error),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 20),
                  label: const Text(TranslationInputCard.retryLabel),
                ),
                if (card.needsLanguagePack)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: onOpenLanguagePacks,
                    child: const Text(TranslationInputCard.languagePackLabel),
                  ),
              ],
            ),
          ],
        );
    }
  }
}
