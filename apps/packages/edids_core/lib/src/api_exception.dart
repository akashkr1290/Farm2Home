/// Error returned by the backend (see GlobalExceptionHandler) or a network failure.
class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, {this.details = const []});

  /// HTTP status, or 0 when the phone could not reach the server.
  final int status;
  final String code;
  final String message;
  final List<dynamic> details;

  bool get isNetwork => status == 0;
  bool get isUnauthorized => status == 401;

  factory ApiException.network() => ApiException(0, 'NETWORK', 'No internet connection');

  factory ApiException.fromBody(int status, Map<String, dynamic>? body) => ApiException(
        status,
        (body?['code'] ?? 'HTTP_$status').toString(),
        (body?['message'] ?? 'Something went wrong').toString(),
        details: (body?['details'] as List?) ?? const [],
      );

  /// First field error, or the general message.
  String get displayMessage {
    if (details.isNotEmpty && details.first is Map) {
      final d = details.first as Map;
      return '${d['field']}: ${d['message']}';
    }
    return message;
  }

  @override
  String toString() => 'ApiException($status $code: $message)';
}
