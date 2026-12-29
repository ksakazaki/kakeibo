/// A failure with a message that can be shown to the user as it is.
final class KakeiboException implements Exception {
  /// The message to show, in Japanese.
  final String message;

  const KakeiboException(this.message);

  @override
  String toString() => message;
}

/// The Google session can't be used any more; the user has to sign in again.
final class SignInRequiredException extends KakeiboException {
  const SignInRequiredException() : super('Googleへの再ログインが必要です。');
}

/// The row to change is no longer in the sheet as the app last saw it.
final class ItemConflictException extends KakeiboException {
  const ItemConflictException()
    : super('このデータはスプレッドシート側で変更または削除されています。最新のデータを確認してください。');
}

/// The connection failed during a write, so the write may or may not have
/// reached the sheet.
final class UnconfirmedWriteException extends KakeiboException {
  const UnconfirmedWriteException()
    : super('保存できたか確認できませんでした。もう一度保存する前に、一覧を更新して確認してください。');
}
