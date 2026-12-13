import 'dart:async' show TimeoutException;
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// 서버 응답을 받지 못한 까닭.
enum ConnectionFailure {
  /// 네트워크가 없거나 서버 주소를 찾지 못했거나 제한 시간 안에 연결되지 않았다.
  unreachable,

  /// 연결된 뒤 응답을 받기 전에 끊겼다.
  interrupted,

  /// 응답 시간 제한을 넘겼다.
  timedOut,

  /// 서버가 연결을 거부했거나 보안 연결(TLS)에 실패했다. 인터넷에는 연결돼 있다.
  rejected,
}

/// 서버에 연결되기까지 기다리는 시간. 응답을 기다리는 시간은 API마다 따로 정한다.
const Duration connectionTimeout = Duration(seconds: 5);

/// 연결 단계를 [connectionTimeout]으로 제한한 HTTP 클라이언트.
http.Client createHttpClient() =>
    IOClient(HttpClient()..connectionTimeout = connectionTimeout);

// 운영체제 오류 번호: Linux·Android / iOS·macOS / Windows.
const _unreachableCodes = {
  101, 110, 113, // ENETUNREACH, ETIMEDOUT, EHOSTUNREACH
  50, 51, 60, 65, // ENETDOWN, ENETUNREACH, ETIMEDOUT, EHOSTUNREACH
  10050, 10051, 10060, 10065, 1231, 121,
};
const _rejectedCodes = {111, 61, 10061, 1225};

/// HTTP 요청이 던진 [error]의 연결 실패 종류. 연결과 상관없는 오류면 null.
ConnectionFailure? connectionFailureOf(Object error) {
  switch (error) {
    case TimeoutException():
      return ConnectionFailure.timedOut;
    case TlsException():
      return ConnectionFailure.rejected;
    case SocketException(:final message, :final osError):
      if (_rejectedCodes.contains(osError?.errorCode)) {
        return ConnectionFailure.rejected;
      }
      // 연결 시간 제한과 주소 찾기 실패는 번호가 없거나 기기마다 달라 문구로 가린다.
      if (_unreachableCodes.contains(osError?.errorCode) ||
          message.contains('timed out') ||
          message.contains('Failed host lookup')) {
        return ConnectionFailure.unreachable;
      }
      return ConnectionFailure.interrupted;
    case http.ClientException() || HttpException():
      return ConnectionFailure.interrupted;
    default:
      return null;
  }
}
