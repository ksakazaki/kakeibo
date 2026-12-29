import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis/sheets/v4.dart' as sheets;
import 'package:http/http.dart' as http;

import '../config.dart';
import 'authorized_http_client.dart';
import 'google_drive_client.dart';
import 'kakeibo_exception.dart';

/// A signed-in user's access to Google.
final class AuthSession {
  final String email;

  /// The client that sends requests as this user.
  final http.Client client;

  const AuthSession({required this.email, required this.client});
}

/// Signs the user in to Google and out again.
abstract interface class AuthService {
  /// Restores the previous session.
  ///
  /// Returns null if the user has to sign in.
  Future<AuthSession?> restore();

  /// Asks the user to sign in.
  ///
  /// Returns null if they cancel.
  Future<AuthSession?> signIn();

  /// Ends the session.
  Future<void> signOut();
}

const _scopes = <String>[
  // Lists spreadsheets by name; can't read the content of other files.
  drive.DriveApi.driveMetadataReadonlyScope,
  sheets.SheetsApi.spreadsheetsScope,
];

/// The [AuthService] for the platform that the app runs on.
AuthService createAuthService() =>
    kIsWeb ? WebGoogleAuthService() : GoogleAuthService();

/// An [AuthService] that uses the Google account on the device.
final class GoogleAuthService implements AuthService {
  final GoogleSignIn _signIn = GoogleSignIn.instance;
  Future<void>? _initialized;
  GoogleSignInAccount? _account;

  Future<void> _initialize() =>
      _initialized ??= _signIn.initialize(serverClientId: googleServerClientId);

  @override
  Future<AuthSession?> restore() => _translateErrors(() async {
    await _initialize();
    final account = await _signIn.attemptLightweightAuthentication();
    if (account == null) return null;
    _account = account;

    final authorization = await account.authorizationClient
        .authorizationForScopes(_scopes);
    if (authorization == null) return null;
    return _createSession(account, authorization.accessToken);
  });

  @override
  Future<AuthSession?> signIn() => _translateErrors(() async {
    await _initialize();
    final account =
        _account ?? await _signIn.authenticate(scopeHint: _scopes);
    _account = account;

    final client = account.authorizationClient;
    final authorization =
        await client.authorizationForScopes(_scopes) ??
        await client.authorizeScopes(_scopes);
    return _createSession(account, authorization.accessToken);
  });

  @override
  Future<void> signOut() async {
    _account = null;
    await _initialize();
    await _signIn.signOut();
  }

  AuthSession _createSession(GoogleSignInAccount account, String token) =>
      AuthSession(
        email: account.email,
        client: AuthorizedHttpClient(
          _GoogleTokenSource(account.authorizationClient, token),
        ),
      );
}

/// An [AuthService] for browsers.
///
/// Only asks for access to the spreadsheets. Google would allow the app to
/// identify the user only through a button of its own, which isn't needed here.
///
/// Browsers get no access beyond the hour for which a token is valid, and lose
/// it when the page is loaded again. The user then has to sign in again.
final class WebGoogleAuthService implements AuthService {
  final GoogleSignIn _signIn = GoogleSignIn.instance;
  Future<void>? _initialized;

  Future<void> _initialize() =>
      _initialized ??= _signIn.initialize(clientId: googleServerClientId);

  /// Prepares [signIn], which has to open its window right after a tap.
  ///
  /// Otherwise the browser would block it. There is never a session to restore.
  @override
  Future<AuthSession?> restore() => _translateErrors(() async {
    await _initialize();
    return null;
  });

  @override
  Future<AuthSession?> signIn() => _translateErrors(() async {
    await _initialize();
    final authorizationClient = _signIn.authorizationClient;
    final authorization = await authorizationClient.authorizeScopes(_scopes);
    final client = AuthorizedHttpClient(
      _GoogleTokenSource(authorizationClient, authorization.accessToken),
    );
    try {
      final email = await GoogleDriveClient(client).loadEmail();
      return AuthSession(email: email, client: client);
    } on KakeiboException {
      client.close();
      rethrow;
    }
  });

  @override
  Future<void> signOut() async {
    await _initialize();
    await _signIn.signOut();
  }
}

/// Runs [action] and turns its errors into ones that can be shown.
///
/// Returns null if the user cancels.
Future<T?> _translateErrors<T>(Future<T?> Function() action) async {
  try {
    return await action();
  } on GoogleSignInException catch (e) {
    switch (e.code) {
      case GoogleSignInExceptionCode.canceled:
      case GoogleSignInExceptionCode.interrupted:
        return null;
      case GoogleSignInExceptionCode.clientConfigurationError:
      case GoogleSignInExceptionCode.providerConfigurationError:
        throw KakeiboException(
          'Googleログインの設定に問題があります。READMEの手順を確認してください。\n${e.description ?? ''}',
        );
      case GoogleSignInExceptionCode.uiUnavailable when kIsWeb:
        throw const KakeiboException(
          'ログイン画面を開けませんでした。ブラウザでこのサイトのポップアップを許可してください。',
        );
      default:
        throw KakeiboException(
          'Googleにログインできませんでした。\n${e.description ?? ''}',
        );
    }
  }
}

/// Keeps a token until shortly before it expires.
class _GoogleTokenSource implements AccessTokenSource {
  /// Less than the hour for which Google's tokens are valid.
  static const _maxAge = Duration(minutes: 45);

  final GoogleSignInAuthorizationClient _client;
  String? _token;
  DateTime _obtainedAt = DateTime.now();

  _GoogleTokenSource(this._client, this._token);

  @override
  Future<String> accessToken() async {
    final token = _token;
    if (token != null && DateTime.now().difference(_obtainedAt) < _maxAge) {
      return token;
    }

    final GoogleSignInClientAuthorization? authorization;
    try {
      authorization = await _client.authorizationForScopes(_scopes);
    } on GoogleSignInException {
      // Usually a connection problem, so don't end the session.
      throw const KakeiboException('Googleに接続できませんでした。通信状況を確認してください。');
    }
    if (authorization == null) throw const SignInRequiredException();
    _obtainedAt = DateTime.now();
    return _token = authorization.accessToken;
  }

  @override
  Future<void> invalidate(String token) async {
    if (_token == token) _token = null;
    // Otherwise Android may return the same token from its cache.
    await _client.clearAuthorizationToken(accessToken: token);
  }
}
