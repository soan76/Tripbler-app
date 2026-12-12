import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '../core/config/api_config.dart';
import '../core/network/api_exception.dart';
import '../core/network/connection_failure.dart';
import '../core/network/translation_api_errors.dart';
import '../models/translation/translation_model.dart';

/// 글 번역 API와 모델 목록(계약: `backend/docs/translation-text-api.md`).
///
/// 실패는 [ApiException]으로 던진다. 시간 초과·연결 실패는 statusCode가 null이다.
class TextTranslationApiService {
  TextTranslationApiService({http.Client? client})
    : _client = client ?? createHttpClient();

  /// 서버 최악 처리 시간(자동 선택: AI 시도 약 65초 + Google 8초)보다 길게 둔다.
  static const Duration _translateTimeout = Duration(seconds: 85);
  static const Duration _modelsTimeout = Duration(seconds: 10);
  static const Duration _reachableTimeout = Duration(seconds: 3);

  /// 서버가 쓸 모델을 정하게 하는 모델 ID.
  static const String autoModelId = 'auto';

  /// 고른 모델이 서버 목록에서 사라졌을 때의 오류 코드.
  static const String modelNotAvailableCode = 'TRANSLATION_MODEL_NOT_AVAILABLE';

  final http.Client _client;

  /// 지금 고를 수 있는 모델. 없으면 빈 목록이다.
  Future<List<TranslationModel>> fetchModels() async {
    final response = await _send(
      () => _client.get(ApiConfig.translationModelsUri),
      _modelsTimeout,
    );
    return _parse(response, (json) {
      if (json case {'models': final List<dynamic> models}) {
        return [for (final model in models) TranslationModel.fromJson(model)];
      }
      throw const FormatException('모델 목록이 없습니다.');
    });
  }

  /// 서버에 닿는지 확인한다. 오류 응답이나 연결 거부도 인터넷에는 연결된 것이다.
  Future<bool> isReachable() async {
    try {
      await _client
          .get(ApiConfig.translationModelsUri)
          .timeout(_reachableTimeout);
      return true;
    } on Exception catch (error) {
      return connectionFailureOf(error) == ConnectionFailure.rejected;
    }
  }

  /// [modelId]가 null이면 서버가 모델을 정한다. 모델을 직접 고르려면 로그인이 필요하다.
  Future<TextTranslationResult> translate({
    required String text,
    required String sourceLanguageCode,
    required String targetLanguageCode,
    String? modelId,
    String? authorizationHeader,
  }) async {
    final response = await _send(
      () => _client.post(
        ApiConfig.translationUri,
        headers: <String, String>{
          'Authorization': ?authorizationHeader,
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode(<String, dynamic>{
          'text': text,
          'sourceLanguageCode': sourceLanguageCode,
          'targetLanguageCode': targetLanguageCode,
          'modelId': modelId ?? autoModelId,
        }),
      ),
      _translateTimeout,
    );
    return _parse(response, (json) {
      if (json case {
        'translatedText': final String translated,
      } when translated.trim().isNotEmpty) {
        final usedModel = json['usedModel'];
        return TextTranslationResult(
          text: translated.trim(),
          usedModel: usedModel == null
              ? null
              : TranslationModel.fromJson(usedModel),
        );
      }
      throw const FormatException('번역 글이 없습니다.');
    });
  }

  Future<http.Response> _send(
    Future<http.Response> Function() request,
    Duration timeout,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        message: '번역 서버 응답 시간이 초과되었습니다. 잠시 후 다시 시도해 주세요.',
        connectionFailure: ConnectionFailure.timedOut,
      );
    } on Exception catch (error) {
      throw ApiException(
        message: '번역 서버에 연결할 수 없습니다. 인터넷 연결 상태를 확인해 주세요.',
        connectionFailure: connectionFailureOf(error),
      );
    }
    if (response.statusCode != 200) throw translationApiErrorFrom(response);
    return response;
  }

  T _parse<T>(
    http.Response response,
    T Function(Map<String, dynamic> json) read,
  ) {
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (json is! Map<String, dynamic>) {
        throw const FormatException('JSON 객체가 아닙니다.');
      }
      return read(json);
    } on FormatException {
      debugPrint('글 번역 응답 해석 실패');
      throw ApiException(
        statusCode: response.statusCode,
        message: '번역 응답 형식이 올바르지 않습니다.',
      );
    }
  }

  void dispose() => _client.close();
}
