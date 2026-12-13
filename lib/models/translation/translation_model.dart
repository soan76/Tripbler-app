import 'package:flutter/foundation.dart' show immutable;

/// 서버가 알려 준 글 번역 모델(`GET /api/v1/translation/models`).
@immutable
class TranslationModel {
  const TranslationModel({
    required this.id,
    required this.name,
    required this.provider,
  });

  /// 값이 빠졌으면 [FormatException]을 던진다.
  factory TranslationModel.fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'name': final String name,
      'provider': final String provider,
    } when id.isNotEmpty && name.isNotEmpty) {
      return TranslationModel(id: id, name: name, provider: provider);
    }
    throw const FormatException('번역 모델 형식이 아닙니다.');
  }

  /// 번역 요청에 보내는 값.
  final String id;
  final String name;

  /// 제공자(gemini, gpt 등). 마크를 고르는 데만 쓴다.
  final String provider;
}

/// 글 번역 결과.
@immutable
class TextTranslationResult {
  const TextTranslationResult({required this.text, this.usedModel});

  final String text;

  /// 실제로 번역한 모델. 번역할 필요가 없었거나 기기에서 번역했으면 null.
  final TranslationModel? usedModel;
}
