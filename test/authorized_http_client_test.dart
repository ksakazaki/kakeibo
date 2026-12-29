import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kakeibo/data/authorized_http_client.dart';

class _Tokens implements AccessTokenSource {
  int _version = 1;

  @override
  Future<String> accessToken() async => 'token$_version';

  @override
  Future<void> invalidate(String token) async => _version++;
}

void main() {
  test('retries once with a new token, sending the same body', () async {
    final received = <(String?, String)>[];
    final client = AuthorizedHttpClient(
      _Tokens(),
      inner: MockClient((request) async {
        final authorization = request.headers['authorization'];
        received.add((authorization, request.body));
        return http.Response('', authorization == 'Bearer token2' ? 200 : 401);
      }),
    );

    final response = await client.post(
      Uri.parse('https://example.com'),
      body: 'data',
    );

    expect(response.statusCode, 200);
    expect(received, [('Bearer token1', 'data'), ('Bearer token2', 'data')]);
  });
}
