import 'connection_failure.dart';

class ApiException implements Exception {
  final int? statusCode;
  final String? code;
  final String message;
  final String? path;
  final DateTime? timestamp;

  /// 서버 응답을 받지 못했을 때 그 까닭. 응답을 받았거나 모르면 null.
  final ConnectionFailure? connectionFailure;

  const ApiException({
    required this.message,
    this.statusCode,
    this.code,
    this.path,
    this.timestamp,
    this.connectionFailure,
  });

  bool get isNetworkError => statusCode == null;

  @override
  String toString() {
    return 'ApiException(statusCode: $statusCode, code: $code, message: $message)';
  }
}
