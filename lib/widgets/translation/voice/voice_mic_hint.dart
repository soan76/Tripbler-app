import 'package:flutter/material.dart';

import '../translation_language_picker.dart';

/// 마이크 위의 글자 안내. 대기 중에는 "탭하여 말하기", 듣는 중에는 지금 듣는 언어를 보인다.
///
/// 원문이 자동 감지이거나 두 언어가 같으면 언어를 고르라는 버튼을 대신 보이고, 누르면 [onFixLanguages]를 부른다.
class VoiceMicHint extends StatelessWidget {
  const VoiceMicHint({
    super.key,
    required this.sourceCode,
    required this.targetCode,
    required this.speakingSource,
    required this.listening,
    required this.localeUnavailable,
    required this.onFixLanguages,
  });

  final String sourceCode;
  final String targetCode;
  final bool speakingSource;
  final bool listening;

  /// 기기가 말할 언어를 인식하지 못해 마이크가 막혔는지. 이때는 누르라고 안내하지 않는다.
  final bool localeUnavailable;
  final VoidCallback onFixLanguages;

  static const String pickSourceLabel = '출발 언어를 골라 주세요';
  static const String sameLanguageLabel = '두 언어를 다르게 골라 주세요';
  static const String tapLabel = '탭하여 말하기';
  static String listeningLabel(String language) => '$language로 듣는 중';

  /// 원문이 자동 감지가 아니고 두 언어가 달라 음성 번역을 할 수 있는지.
  static bool canSpeak(String source, String target) =>
      source != 'auto' && source != target;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final labelStyle = theme.textTheme.titleSmall;
    if (!canSpeak(sourceCode, targetCode)) {
      // 마이크를 쓸 수 없는 상태라 테두리만 있는 오류색으로 다르게 보이고, 누르면 언어를 고른다.
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: colorScheme.error,
          side: BorderSide(color: colorScheme.error),
          textStyle: labelStyle,
        ),
        onPressed: onFixLanguages,
        icon: const Icon(Icons.translate, size: 20),
        label: Text(
          sourceCode == 'auto' ? pickSourceLabel : sameLanguageLabel,
          textAlign: TextAlign.center,
        ),
      );
    }
    final language = translationLanguageLabel(
      speakingSource ? sourceCode : targetCode,
    );
    // 안내가 없거나 버튼으로 바뀌어도 카드 목록의 높이가 달라지지 않게 같은 높이를 둔다.
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      alignment: Alignment.center,
      child: localeUnavailable
          ? null
          : Text(
              listening ? listeningLabel(language) : tapLabel,
              textAlign: TextAlign.center,
              style: labelStyle?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
    );
  }
}
