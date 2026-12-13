import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tripbler/core/network/api_exception.dart';
import 'package:tripbler/core/network/connection_failure.dart';
import 'package:tripbler/services/text_translation_api_service.dart';

void main() {
  http.Response json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status);

  TextTranslationApiService serve(
    http.Response Function(http.Request request) handler,
  ) => TextTranslationApiService(
    client: MockClient((request) async => handler(request)),
  );

  Matcher apiError({int? status, String? code}) => throwsA(
    isA<ApiException>()
        .having((e) => e.statusCode, 'statusCode', status)
        .having((e) => e.code, 'code', code),
  );

  test('모델 목록을 읽고 빈 목록은 실패가 아니다', () async {
    final models = await serve((request) {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/v1/translation/models');
      return json({
        'models': [
          {'id': 'g', 'name': 'Gemini 새 모델', 'provider': 'gemini'},
        ],
      });
    }).fetchModels();
    expect(models.single.id, 'g');
    expect(models.single.name, 'Gemini 새 모델');

    expect(await serve((_) => json({'models': []})).fetchModels(), isEmpty);
  });

  test('목록 형식이 다르거나 서버·연결 오류면 실패한다', () async {
    await expectLater(
      serve((_) => json({})).fetchModels(),
      apiError(status: 200),
    );
    await expectLater(
      serve(
        (_) => json({
          'models': [
            {'id': 'g'},
          ],
        }),
      ).fetchModels(),
      apiError(status: 200),
    );
    await expectLater(
      serve((_) => json({'code': 'X'}, 500)).fetchModels(),
      apiError(status: 500, code: 'X'),
    );
    await expectLater(
      serve((_) => throw http.ClientException('x')).fetchModels(),
      apiError(),
    );
  });

  test('고른 모델 ID와 인증을 보내고 실제 쓴 모델을 읽는다', () async {
    final result =
        await serve((request) {
          expect(request.headers['Authorization'], 'Bearer t');
          expect(jsonDecode(request.body)['modelId'], 'm-1');
          return json({
            'translatedText': '안녕',
            'usedModel': {'id': 'm-1', 'name': 'M', 'provider': 'gpt'},
          });
        }).translate(
          text: 'hi',
          sourceLanguageCode: 'en',
          targetLanguageCode: 'ko',
          modelId: 'm-1',
          authorizationHeader: 'Bearer t',
        );
    expect(result.text, '안녕');
    expect(result.usedModel?.id, 'm-1');
  });

  test('모델을 고르지 않으면 auto를 보내고 인증이 없으면 헤더를 뺀다', () async {
    final result = await serve(
      (request) {
        expect(request.headers.containsKey('Authorization'), isFalse);
        expect(jsonDecode(request.body)['modelId'], 'auto');
        return json({'translatedText': '안녕', 'usedModel': null});
      },
    ).translate(text: 'hi', sourceLanguageCode: 'en', targetLanguageCode: 'ko');
    expect(result.usedModel, isNull);
  });

  test('서버가 모델을 거절하면 오류 코드를 알린다', () async {
    await expectLater(
      serve(
        (_) => json({
          'code': 'TRANSLATION_MODEL_NOT_AVAILABLE',
          'message': '없음',
        }, 400),
      ).translate(
        text: 'hi',
        sourceLanguageCode: 'en',
        targetLanguageCode: 'ko',
        modelId: 'm',
      ),
      apiError(
        status: 400,
        code: TextTranslationApiService.modelNotAvailableCode,
      ),
    );
  });

  test('서버에 닿는지는 오류 응답이 와도 닿은 것이고, 응답이 없으면 아니다', () async {
    expect(await serve((_) => json({}, 503)).isReachable(), isTrue);
    expect(
      await serve((_) => throw http.ClientException('x')).isReachable(),
      isFalse,
    );
    expect(
      await serve((_) => throw const HandshakeException()).isReachable(),
      isTrue,
    );
  });

  test('연결 실패에 종류를 담는다', () async {
    await expectLater(
      serve(
        (_) => throw const SocketException('Failed host lookup: x'),
      ).fetchModels(),
      throwsA(
        isA<ApiException>().having(
          (e) => e.connectionFailure,
          'connectionFailure',
          ConnectionFailure.unreachable,
        ),
      ),
    );
  });
}
