import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tripbler/core/network/connection_failure.dart';

void main() {
  SocketException socket(String message, [int? code]) => SocketException(
    message,
    osError: code == null ? null : OSError('', code),
  );

  test('오류를 연결 실패 종류로 나눈다', () {
    final cases = <Object, ConnectionFailure?>{
      socket('Failed host lookup: x', 7): ConnectionFailure.unreachable,
      socket('HTTP connection timed out after 0:00:05'):
          ConnectionFailure.unreachable,
      socket('Connection failed', 101): ConnectionFailure.unreachable,
      socket('Connection failed', 51): ConnectionFailure.unreachable,
      socket('Connection refused', 111): ConnectionFailure.rejected,
      socket('Connection refused', 61): ConnectionFailure.rejected,
      const HandshakeException('x'): ConnectionFailure.rejected,
      socket('Connection reset by peer', 104): ConnectionFailure.interrupted,
      http.ClientException('Connection closed'): ConnectionFailure.interrupted,
      TimeoutException('x'): ConnectionFailure.timedOut,
      const FormatException(): null,
      const FileSystemException(): null,
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      expect(connectionFailureOf(key), value, reason: '$key');
    }
  });

  test('실제 연결 거부를 거부로 본다', () async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    final client = createHttpClient();
    addTearDown(client.close);
    Object? error;
    try {
      await client.get(Uri.parse('http://127.0.0.1:$port'));
    } catch (e) {
      error = e;
    }
    expect(connectionFailureOf(error!), ConnectionFailure.rejected);
  });

  test('실제로 응답 전에 끊기면 끊김으로 본다', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    server.listen((socket) => socket.listen((_) => socket.destroy()));
    final client = createHttpClient();
    addTearDown(client.close);
    Object? error;
    try {
      await client.get(Uri.parse('http://127.0.0.1:${server.port}'));
    } catch (e) {
      error = e;
    }
    expect(connectionFailureOf(error!), ConnectionFailure.interrupted);
  });
}
