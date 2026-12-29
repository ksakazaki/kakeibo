import 'package:http/http.dart' as http;

/// A source of tokens that authorize requests to Google.
abstract interface class AccessTokenSource {
  /// Returns a token that is believed to be valid.
  ///
  /// Throws a `SignInRequiredException` if the user has to sign in again.
  Future<String> accessToken();

  /// Discards [token], which the server has rejected.
  Future<void> invalidate(String token);
}

/// A client that adds an access token to each request.
///
/// It retries once with a new token if the server rejects the first. Google's
/// tokens expire after about an hour, so a client with one fixed token stops
/// working while the app is open.
final class AuthorizedHttpClient extends http.BaseClient {
  final AccessTokenSource _tokens;
  final http.Client _inner;

  /// Creates a client that sends its requests through [inner].
  AuthorizedHttpClient(this._tokens, {http.Client? inner})
    : _inner = inner ?? http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // A request can only be sent once, so keep the body for the retry.
    final body = await request.finalize().toBytes();

    final token = await _tokens.accessToken();
    final response = await _inner.send(_authorized(request, body, token));
    if (response.statusCode != 401) return response;

    await response.stream.drain<void>();
    await _tokens.invalidate(token);
    final newToken = await _tokens.accessToken();
    return _inner.send(_authorized(request, body, newToken));
  }

  /// A copy of [original] with the given [body] that carries [token].
  static http.Request _authorized(
    http.BaseRequest original,
    List<int> body,
    String token,
  ) {
    final request = http.Request(original.method, original.url)
      ..followRedirects = original.followRedirects
      ..maxRedirects = original.maxRedirects
      ..persistentConnection = original.persistentConnection
      ..headers.addAll(original.headers)
      ..bodyBytes = body;
    request.headers.removeWhere(
      (name, _) => name.toLowerCase() == 'content-length',
    );
    request.headers['authorization'] = 'Bearer $token';
    return request;
  }

  @override
  void close() => _inner.close();
}
