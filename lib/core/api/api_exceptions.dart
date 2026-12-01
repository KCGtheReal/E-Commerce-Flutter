enum ApiErrorCategory { offline, timeout, general }

ApiErrorCategory classifyErrorMessage(String message) {
  final normalized = message.trim().toLowerCase();
  if (normalized.isEmpty) {
    return ApiErrorCategory.offline;
  }
  if (normalized.contains('timed out') ||
      normalized.contains('timeoutexception') ||
      normalized.contains('network_timeout')) {
    return ApiErrorCategory.timeout;
  }
  const offlineMarkers = <String>[
    'failed host lookup',
    'socketexception',
    'clientexception',
    'handshakeexception',
    'connection refused',
    'connection reset',
    'connection closed',
    'connection terminated',
    'network is unreachable',
    'no route to host',
    'no address associated',
    'failed to fetch',
    'xmlhttprequest',
    'trycloudflare.com',
    'unable to reach',
    'unable to connect',
    'store is currently offline',
    'store is temporarily offline',
    'server error (502)',
    'server error (503)',
    'server error (52',
    'server error (530)',
  ];
  for (final marker in offlineMarkers) {
    if (normalized.contains(marker)) {
      return ApiErrorCategory.offline;
    }
  }
  return ApiErrorCategory.general;
}

String sanitizeNetworkErrorMessage(
  String rawMessage, {
  bool isTimeout = false,
}) {
  if (isTimeout ||
      classifyErrorMessage(rawMessage) == ApiErrorCategory.timeout) {
    return 'Connection timed out. Please check your internet connection and try again.';
  }
  return 'Unable to connect to the store right now. Please make sure the store server is running or check your internet connection, then try again.';
}

class ApiException implements Exception {
  const ApiException({
    required this.statusCode,
    required this.message,
    this.code,
    this.errors = const <String, List<String>>{},
  });

  final int statusCode;
  final String message;
  final String? code;
  final Map<String, List<String>> errors;

  bool get isUnauthenticated => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isNotFound => statusCode == 404;
  bool get isValidation => statusCode == 422;
  bool get isRateLimited => statusCode == 429;
  bool get isNetworkError => statusCode == 0;

  String? fieldError(String field) {
    final list = errors[field];
    if (list == null || list.isEmpty) {
      return null;
    }
    return list.first;
  }

  String get firstErrorMessage {
    for (final list in errors.values) {
      if (list.isNotEmpty) {
        return list.first;
      }
    }
    return message;
  }

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}
