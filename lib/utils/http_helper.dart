import 'package:http/http.dart' as http;

/// Limits waiting for headers and gaps between non-empty response chunks.
/// Active downloads have no total time limit. Close the client when finished.
class InactivityHttpClient extends http.BaseClient {
  static const defaultTimeout = Duration(seconds: 30);

  final http.Client _client;
  final Duration inactivityTimeout;

  InactivityHttpClient({
    http.Client? client,
    this.inactivityTimeout = defaultTimeout,
  }) : _client = client ?? http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _client.send(request).timeout(inactivityTimeout);
    return http.StreamedResponse(
      response.stream
          .where((chunk) => chunk.isNotEmpty)
          .timeout(inactivityTimeout),
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _client.close();
}

class HttpHelper {
  // This function sends an HTTP GET request to the specified URI and follows redirects up to a maximum number of times.
  Future<http.StreamedResponse> sendRequestWithRedirects(
    http.Client client,
    Uri uri,
    Map<String, String> headers, {
    int maxRedirects = 5,
  }) async {
    Uri currentUri = uri;

    for (int i = 0; i < maxRedirects; i++) {
      final request = http.Request("GET", currentUri)
        ..headers.addAll(headers)
        ..followRedirects = false;

      final response = await client.send(request);

      if (response.statusCode < 300 || response.statusCode >= 400) {
        return response;
      }

      final location = response.headers['location'];
      if (location == null) {
        return response;
      }

      final nextUri = Uri.parse(location);

      print("Redirect ${i + 1}: $currentUri → $nextUri");

      currentUri =
          nextUri.isAbsolute ? nextUri : currentUri.resolveUri(nextUri);
    }

    throw Exception("Too many redirects");
  }

  String encodeCookies(Map<String, String> cookies) {
    return cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  String getFileNameFromContentDispositionHeader(String header) {
    final match = RegExp(r'filename="?([^"]+)"?').firstMatch(header);
    return match != null ? match.group(1)! : 'unknown_filename';
  }

  Map<String, String> parseHeaders(String raw) {
    final Map<String, String> headers = {};

    if (raw.trim().isEmpty) return headers;

    final parts = raw.split(';');

    for (var part in parts) {
      try {
        final trimmed = part.trim();
        if (trimmed.isEmpty) continue;

        final index = trimmed.indexOf(':');

        if (index <= 0 || index == trimmed.length - 1) continue;

        final key = trimmed.substring(0, index).trim();
        final value = trimmed.substring(index + 1).trim();

        if (key.isEmpty) continue;

        headers[key] = value;
      } catch (_) {
        continue;
      }
    }

    return headers;
  }
}
