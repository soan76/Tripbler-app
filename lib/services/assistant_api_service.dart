import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/config/api_config.dart';
import '../core/network/api_exception.dart';
import '../core/network/connection_failure.dart';
import '../models/assistant/assistant_request.dart';
import '../models/assistant/assistant_response.dart';

/// AI 집사 API(계약: `backend/docs/assistant-api.md`). 로그인 헤더는 호출하는 쪽이 넣는다.
///
/// 실패는 [AssistantApiException]으로 던진다. 응답을 받지 못했으면 statusCode가 null이고
/// [ApiException.connectionFailure]에 까닭이 있다. 문구는 화면 쪽(템플릿 문구)이 정한다.
class AssistantApiService {
  AssistantApiService({http.Client? client})
    : _client = client ?? createHttpClient();

  /// 서버 처리 상한(20초)보다 길게 기다린다(계약 8절).
  static const Duration messageTimeout = Duration(seconds: 25);
  static const Duration _smallTimeout = Duration(seconds: 10);

  final http.Client _client;

  Future<AssistantResponse> sendMessage(
    AssistantRequest request, {
    required String authorizationHeader,
  }) async {
    final response = await _send(
      () => _client.post(
        ApiConfig.assistantMessagesUri,
        headers: {
          'Authorization': authorizationHeader,
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonEncode(request.toJson()),
      ),
      messageTimeout,
      expected: 200,
    );
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (json is! Map<String, dynamic>) {
        throw const FormatException('JSON 객체가 아닙니다.');
      }
      return AssistantResponse.fromJson(json);
    } on FormatException {
      throw AssistantApiException(
        statusCode: response.statusCode,
        code: AssistantApiException.invalidResponse,
        message: '집사 응답 형식이 올바르지 않습니다.',
      );
    }
  }

  /// 처리 중인 요청 취소. 이미 끝난 요청이어도 서버는 204로 답한다.
  Future<void> cancel(
    String requestId, {
    required String authorizationHeader,
  }) => _send(
    () => _client.post(
      ApiConfig.assistantCancelUri(requestId),
      headers: {'Authorization': authorizationHeader},
    ),
    _smallTimeout,
    expected: 204,
  );

  /// 대화 삭제. 없는 대화여도 서버는 204로 답한다.
  Future<void> deleteConversation(
    String conversationId, {
    required String authorizationHeader,
  }) => _send(
    () => _client.delete(
      ApiConfig.assistantConversationUri(conversationId),
      headers: {'Authorization': authorizationHeader},
    ),
    _smallTimeout,
    expected: 204,
  );

  Future<http.Response> _send(
    Future<http.Response> Function() request,
    Duration timeout, {
    required int expected,
  }) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException {
      throw const AssistantApiException(
        message: '집사 응답 시간이 초과되었습니다.',
        connectionFailure: ConnectionFailure.timedOut,
      );
    } on Exception catch (error) {
      throw AssistantApiException(
        message: '집사 서버에 연결할 수 없습니다.',
        connectionFailure: connectionFailureOf(error),
      );
    }
    if (response.statusCode != expected) {
      throw AssistantApiException.fromResponse(response);
    }
    return response;
  }

  void dispose() => _client.close();
}

/// 집사 API 실패. 429면 [retryAfter]가 서버의 `Retry-After`다.
class AssistantApiException extends ApiException {
  const AssistantApiException({
    required super.message,
    super.statusCode,
    super.code,
    super.connectionFailure,
    this.retryAfter,
  });

  /// 200 응답의 본문을 읽지 못했다(앱이 정한 코드).
  static const String invalidResponse = 'INVALID_ASSISTANT_RESPONSE';
  static const String conversationNotFound = 'ASSISTANT_CONVERSATION_NOT_FOUND';

  /// 대화가 서버에서 사라진 404인지(다른 404는 일반 서버 오류로 본다).
  static bool isConversationGone(Object error) =>
      error is ApiException &&
      error.statusCode == 404 &&
      error.code == conversationNotFound;

  final Duration? retryAfter;

  factory AssistantApiException.fromResponse(http.Response response) {
    String? code;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map && decoded['code'] is String) {
        code = decoded['code'] as String;
      }
    } catch (_) {
      // 본문이 JSON이 아니면 상태 코드로만 판단한다.
    }
    final seconds = int.tryParse(response.headers['retry-after'] ?? '');
    return AssistantApiException(
      statusCode: response.statusCode,
      code: code,
      message: '집사 요청이 실패했습니다(${response.statusCode}).',
      retryAfter: seconds == null || seconds < 0
          ? null
          : Duration(seconds: seconds),
    );
  }
}
