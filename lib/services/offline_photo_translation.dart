import 'dart:async' show Completer;
import 'dart:ui' show Rect;

import 'package:google_mlkit_language_id/google_mlkit_language_id.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import '../core/network/api_exception.dart';
import '../domain/translation/photo_paragraphs.dart';
import '../models/translation/photo_translation_result.dart';

/// 오프라인 사진 번역 실패. [retryable]이 false면 같은 사진·같은 언어로 다시 보내도 같은 오류다
/// (원문 언어 감지 실패, 지원하지 않는 언어).
class OfflineTranslationException extends ApiException {
  const OfflineTranslationException({
    required super.message,
    this.retryable = false,
    this.needsLanguagePack = false,
  });

  final bool retryable;

  /// 언어팩을 내려받으면 번역할 수 있는 실패인지.
  final bool needsLanguagePack;
}

class OfflinePhotoTranslation {
  final _models = OnDeviceTranslatorModelManager();
  bool _busy = false;
  bool _installing = false;

  /// 번역은 한 번에 하나만 되므로 앞 번역이 끝난 뒤 시작한다.
  Future<void> _translations = Future.value();

  static const languages = {'ko': '한국어', 'en': '영어', 'ja': '일본어', 'zh': '중국어'};

  static const _undetectedMessage = '원문 언어를 감지하지 못했습니다. 원문 언어를 선택해 주세요.';
  static const _unsupportedSourceMessage =
      '오프라인 번역은 한국어·영어·일본어·중국어 원문만 번역할 수 있습니다.';
  static const _unsupportedTargetMessage =
      '오프라인 번역은 한국어·영어·일본어·중국어로만 번역할 수 있습니다.';

  Future<bool> isInstalled(String code) =>
      code == 'en' ? Future.value(true) : _models.isModelDownloaded(code);

  Future<bool> changeInstallation(String code, {required bool install}) =>
      _run(() async {
        _installing = install;
        try {
          return await (install
              ? _models.downloadModel(code)
              : _models.deleteModel(code));
        } finally {
          _installing = false;
        }
      });

  /// 문단을 번역한다. [onStart]는 언어와 언어팩을 확인하고 번역을 시작할 때 부른다.
  /// [isNeeded]가 false가 되면(사진을 버리는 등) 시작하지 않거나 멈추고 실패한다.
  /// 언어팩이 없으면 [packPlace]에서 내려받으라고 알린다.
  Future<PhotoTranslationResult> translate(
    List<OcrParagraph> paragraphs,
    String source,
    String target, {
    void Function()? onStart,
    bool Function()? isNeeded,
    String packPlace = '번역 기본 화면에서 ',
  }) => _queued(() async {
    _checkNeeded(isNeeded);
    final to = _language(target, _unsupportedTargetMessage);
    final detected = source == 'auto' ? await _detect(paragraphs) : source;
    final from = _language(
      detected,
      source == 'auto' ? _undetectedMessage : _unsupportedSourceMessage,
    );
    if (from != to) {
      final missing = [
        for (final code in [detected, target])
          if (!await isInstalled(code)) languages[code],
      ];
      if (missing.isNotEmpty) {
        throw OfflineTranslationException(
          message:
              '오프라인 번역에는 ${missing.join('·')} 언어팩이 필요해요. '
              '인터넷에 연결한 뒤 $packPlace내려받아 주세요.',
          retryable: true,
          needsLanguagePack: true,
        );
      }
    }
    onStart?.call();

    final translator = from == to
        ? null
        : OnDeviceTranslator(sourceLanguage: from, targetLanguage: to);
    final result = <TranslatedParagraph>[];
    try {
      for (final paragraph in paragraphs) {
        _checkNeeded(isNeeded);
        final translated =
            await translator?.translateText(paragraph.text) ?? paragraph.text;
        if (translated.trim().isEmpty) continue;
        result.add(
          TranslatedParagraph(
            id: paragraph.id,
            original: paragraph.text,
            translated: translated,
            uncertain: false,
            source: PhotoTranslationSource.offline,
          ),
        );
      }
    } finally {
      await translator?.close();
    }
    return PhotoTranslationResult(
      sourceLanguageCode: detected,
      targetLanguageCode: target,
      paragraphs: List.unmodifiable(result),
    );
  });

  /// 글 하나를 번역한다. 실패 기준은 [translate]와 같다.
  Future<String> translateText(
    String text,
    String source,
    String target, {
    void Function()? onStart,
  }) async {
    final result = await translate(
      [OcrParagraph(id: 'p1', text: text, box: Rect.zero)],
      source,
      target,
      onStart: onStart,
      packPlace: '',
    );
    if (result.paragraphs.isEmpty) {
      throw const OfflineTranslationException(
        message: '번역 결과가 비어 있습니다. 다시 시도해 주세요.',
        retryable: true,
      );
    }
    return result.paragraphs.single.translated;
  }

  /// [code]가 지원 언어가 아니면 [unsupportedMessage]로 실패한다.
  static TranslateLanguage _language(String code, String unsupportedMessage) {
    if (!languages.containsKey(code)) {
      throw OfflineTranslationException(message: unsupportedMessage);
    }
    return TranslateLanguage.values.firstWhere(
      (language) => language.bcpCode == code,
    );
  }

  static Future<String> _detect(List<OcrParagraph> paragraphs) async {
    final identifier = LanguageIdentifier(confidenceThreshold: 0.5);
    try {
      return await identifier.identifyLanguage(
        paragraphs.map((paragraph) => paragraph.text).join(' '),
      );
    } finally {
      await identifier.close();
    }
  }

  static void _checkNeeded(bool Function()? isNeeded) {
    if (isNeeded != null && !isNeeded()) {
      throw const OfflineTranslationException(message: '필요 없어진 번역을 멈췄습니다.');
    }
  }

  Future<T> _queued<T>(Future<T> Function() operation) async {
    final previous = _translations;
    final done = Completer<void>();
    _translations = done.future;
    try {
      await previous;
      return await _run(operation);
    } finally {
      done.complete();
    }
  }

  Future<T> _run<T>(Future<T> Function() operation) async {
    if (_busy) {
      throw OfflineTranslationException(
        message: _installing
            ? '언어팩을 내려받는 중이에요. 끝나면 다시 시도해 주세요.'
            : '진행 중인 오프라인 작업이 끝나면 다시 시도해 주세요.',
        retryable: true,
      );
    }
    _busy = true;
    try {
      return await operation();
    } finally {
      _busy = false;
    }
  }
}
