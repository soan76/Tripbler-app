import 'package:flutter/material.dart';

import '../translation_language_picker.dart';

/// 마이크 위의 발화 언어 알약. 지금 말할 언어를 보이고, 누르면 말할 차례를 바꾼다.
///
/// 원문이 자동 감지이거나 두 언어가 같으면 언어를 고르라고 안내하고, 누르면 [onFixLanguages]를 부른다.
class VoiceSpeakerToggle extends StatelessWidget {
  const VoiceSpeakerToggle({
    super.key,
    required this.sourceCode,
    required this.targetCode,
    required this.speakingSource,
    required this.listening,
    required this.onSwitch,
    required this.onFixLanguages,
  });

  final String sourceCode;
  final String targetCode;
  final bool speakingSource;
  final bool listening;

  /// null이면(듣는 중 등) 바꿀 수 없다.
  final VoidCallback? onSwitch;
  final VoidCallback onFixLanguages;

  static const String pickSourceLabel = '출발 언어를 골라 주세요';
  static const String sameLanguageLabel = '두 언어를 다르게 골라 주세요';
  static String speakLabel(String language) => '$language로 말하기';
  static String listeningLabel(String language) => '$language로 듣는 중';
  static const String switchHint = '말할 언어 바꾸기';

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
    // 듣는 중에는 바꿀 수 없지만 흐리게 두지 않고 강조색으로 채워 지금 듣는 언어를 분명히 보인다.
    final background = listening
        ? colorScheme.primary
        : colorScheme.secondaryContainer;
    final foreground = listening
        ? colorScheme.onPrimary
        : colorScheme.onSecondaryContainer;
    return Semantics(
      hint: onSwitch == null ? null : switchHint,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          backgroundColor: background,
          foregroundColor: foreground,
          disabledBackgroundColor: listening ? background : null,
          disabledForegroundColor: listening ? foreground : null,
          textStyle: labelStyle,
        ),
        onPressed: onSwitch,
        icon: Icon(listening ? Icons.mic : Icons.swap_horiz, size: 20),
        label: Text(
          listening ? listeningLabel(language) : speakLabel(language),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
