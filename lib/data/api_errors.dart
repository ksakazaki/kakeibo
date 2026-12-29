import 'package:googleapis/sheets/v4.dart' show DetailedApiRequestError;

import 'kakeibo_exception.dart';

const _timeout = Duration(seconds: 30);

/// Runs a request that changes nothing.
///
/// Throws a [KakeiboException] if it fails.
Future<T> translateReadErrors<T>(Future<T> Function() request) async {
  try {
    return await request().timeout(_timeout);
  } on KakeiboException {
    rethrow;
  } on DetailedApiRequestError catch (e) {
    throw _fromStatus(e);
  } on Exception {
    throw const KakeiboException('Googleに接続できませんでした。通信状況を確認してください。');
  }
}

/// Runs a request that changes a sheet.
///
/// Throws a [KakeiboException] if it fails, and more precisely an
/// [UnconfirmedWriteException] if it may have succeeded all the same. Unlike
/// with a read, a lost connection doesn't mean that nothing happened. Repeating
/// the write could enter an item twice, so the user has to know.
Future<T> translateWriteErrors<T>(Future<T> Function() request) async {
  try {
    return await request().timeout(_timeout);
  } on KakeiboException {
    rethrow; // Thrown before the request was sent.
  } on DetailedApiRequestError catch (e) {
    final status = e.status;
    final isServerError = status == null || status >= 500;
    if (isServerError) throw const UnconfirmedWriteException();
    throw _fromStatus(e);
  } on Exception {
    throw const UnconfirmedWriteException();
  }
}

KakeiboException _fromStatus(DetailedApiRequestError e) => switch (e.status) {
  401 => const SignInRequiredException(),
  403 => KakeiboException(
    'アクセスが許可されていません。編集権限と、ログイン時に許可した項目を確認してください。\n${e.message ?? ''}',
  ),
  404 => const KakeiboException('スプレッドシートが見つかりません。'),
  429 => const KakeiboException('アクセスが集中しています。1分ほど待ってからお試しください。'),
  _ => KakeiboException('Googleのエラーが発生しました(${e.status})。\n${e.message ?? ''}'),
};
