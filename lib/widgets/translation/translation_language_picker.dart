import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/translation/photo_translation_provider.dart';
import '../../providers/translation/translation_provider.dart'
    show TranslationState;
import 'photo/photo_language_pill.dart';

/// 번역 화면들이 함께 쓰는 언어 목록(자동 감지 포함).
final translationLanguages = const TranslationState().languages;

/// [code] 언어의 화면 이름. 목록에 없는 코드면 코드를 그대로 보인다.
String translationLanguageLabel(String code) {
  for (final language in translationLanguages) {
    if (language.code == code) return language.label;
  }
  return code;
}

/// 원문([source]가 true) 또는 번역 언어를 고르는 시트를 열고, 고른 언어를 공유 언어 쌍에 반영한다.
///
/// 반대쪽과 같은 언어를 고르면 맞바꾼다. 자동 감지는 번역 언어가 될 수 없어 다른 언어로 바꾼다.
/// [allowAuto]가 false면 원문 목록에서도 자동 감지를 뺀다(음성 번역).
Future<void> pickTranslationLanguage(
  BuildContext context,
  WidgetRef ref, {
  required bool source,
  bool allowAuto = true,
}) async {
  final languages = ref.read(photoTranslationProvider);
  final current = source
      ? languages.sourceLanguageCode
      : languages.targetLanguageCode;
  final other = source
      ? languages.targetLanguageCode
      : languages.sourceLanguageCode;
  final picked = await showTranslationLanguageSheet(
    context,
    title: source
        ? PhotoLanguagePill.sourceLabel
        : PhotoLanguagePill.targetLabel,
    current: current,
    options: source && allowAuto
        ? translationLanguages
        : [
            for (final language in translationLanguages)
              if (language.code != 'auto') language,
          ],
  );
  if (!context.mounted || picked == null || picked == current) return;
  final nextOther = picked != other
      ? other
      : current != 'auto'
      ? current
      : picked == 'ko'
      ? 'en'
      : 'ko';
  ref
      .read(photoTranslationProvider.notifier)
      .changeLanguages(
        source: source ? picked : nextOther,
        target: source ? nextOther : picked,
      );
}

/// 공유 언어 쌍의 원문과 번역 언어를 맞바꾼다.
void swapTranslationLanguages(WidgetRef ref) {
  final languages = ref.read(photoTranslationProvider);
  ref
      .read(photoTranslationProvider.notifier)
      .changeLanguages(
        source: languages.targetLanguageCode,
        target: languages.sourceLanguageCode,
      );
}
