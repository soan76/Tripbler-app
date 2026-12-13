import 'dart:async';

import 'package:tripbler/core/network/api_exception.dart';
import 'package:tripbler/core/network/connection_failure.dart';
import 'package:tripbler/models/translation/translation_model.dart';
import 'package:tripbler/services/text_translation_api_service.dart';

const fakeTranslationModels = [
  TranslationModel(id: 'gemini-x', name: 'Gemini X', provider: 'gemini'),
  TranslationModel(id: 'gpt-x', name: 'GPT X', provider: 'gpt'),
];

/// 인터넷에 연결할 수 없을 때의 오류.
const fakeUnreachable = ApiException(
  message: '연결할 수 없음',
  connectionFailure: ConnectionFailure.unreachable,
);

/// 글 번역 API 가짜. 기본은 `통:<원문>`으로 바로 답하고, 모델 ID가 없으면 Gemini X를 썼다고 알린다.
/// [errors]에 있는 글자는 그 예외를 던지고, [hold]이면 테스트가 [pending]으로 완료 시점을 정한다.
class FakeTextApi extends TextTranslationApiService {
  final List<String> calls = [];
  final List<String?> modelIds = [];
  final List<String?> headers = [];
  final Map<String, Object> errors = {};
  final Map<String, Completer<String>> pending = {};
  bool hold = false;

  /// gpt-x 요청에만 던지는 예외.
  Object? chosenModelError;

  List<TranslationModel> models = fakeTranslationModels;
  Object? modelsError;

  /// null이 아니면 목록 요청이 이것을 기다린다.
  Completer<void>? modelsGate;
  int modelsCalls = 0;

  /// 연결 확인 결과.
  bool reachable = true;
  int reachableCalls = 0;

  /// null이 아니면 연결 확인이 이것을 기다린다.
  Completer<void>? reachableGate;

  @override
  Future<bool> isReachable() async {
    reachableCalls++;
    await reachableGate?.future;
    return reachable;
  }

  @override
  Future<List<TranslationModel>> fetchModels() async {
    modelsCalls++;
    await modelsGate?.future;
    final error = modelsError;
    if (error != null) throw error;
    return models;
  }

  @override
  Future<TextTranslationResult> translate({
    required String text,
    required String sourceLanguageCode,
    required String targetLanguageCode,
    String? modelId,
    String? authorizationHeader,
  }) async {
    calls.add(text);
    modelIds.add(modelId);
    headers.add(authorizationHeader);
    final modelError = chosenModelError;
    if (modelId == 'gpt-x' && modelError != null) throw modelError;
    var translated = '통:$text';
    if (hold) {
      translated = await (pending[text] = Completer<String>()).future;
    }
    final error = errors[text];
    if (error != null) throw error;
    return TextTranslationResult(
      text: translated,
      usedModel: fakeTranslationModels.firstWhere(
        (model) => model.id == (modelId ?? 'gemini-x'),
      ),
    );
  }
}
